#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/hid/IOHIDDevice.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static IOHIDDeviceRef g_vendor_dev = NULL;
static uint32_t g_vendor_max_out = 64;
static IOHIDDeviceRef g_kbd_dev = NULL;

static uint8_t g_prev_mod = 0;
static uint8_t g_prev_keys[6] = {0};
static uint16_t g_prev_consumer = 0;

static uint32_t get_int_prop(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef ref = IOHIDDeviceGetProperty(dev, key);
    if (!ref || CFGetTypeID(ref) != CFNumberGetTypeID()) return 0;
    int32_t val = 0;
    CFNumberGetValue((CFNumberRef)ref, kCFNumberSInt32Type, &val);
    return (uint32_t)val;
}

static long long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (long long)ts.tv_sec * 1000LL + ts.tv_nsec / 1000000LL;
}

static int key_in_arr(uint8_t k, const uint8_t arr[6]) {
    if (k == 0) return 1;
    for (int i = 0; i < 6; i++) {
        if (arr[i] == k) return 1;
    }
    return 0;
}

static void emit_hex(const uint8_t *data, CFIndex len) {
    printf("\"");
    for (CFIndex i = 0; i < len; i++) {
        printf("%02x%s", data[i], (i + 1 < len) ? " " : "");
    }
    printf("\"");
}

typedef struct {
    uint32_t usagePage;
    uint32_t usage;
    uint8_t *buf;
    CFIndex bufSize;
} DevCtx;

static void report_cb(void *context, IOReturn result, void *sender,
                      IOHIDReportType type, uint32_t reportID,
                      uint8_t *report, CFIndex reportLength) {
    DevCtx *ctx = (DevCtx *)context;
    long long ts = now_ms();

    /* Always emit raw packet for live monitor */
    printf("{\"type\":\"raw\",\"ts\":%lld,\"iface\":\"0x%04x:0x%02x\",\"reportId\":%u,\"len\":%ld,\"hex\":",
           ts, ctx->usagePage, ctx->usage, reportID, (long)reportLength);
    emit_hex(report, reportLength);
    printf("}\n");

    if (ctx->usagePage == 0x0001 && ctx->usage == 0x06) {
        if (reportID == 0x01 && reportLength >= 8) {
            /* Standard keyboard report: [id, mod, reserved, k0..k5] */
            uint8_t mod = report[1];
            uint8_t keys[6] = {0};
            for (int i = 0; i < 6 && (3 + i) < reportLength; i++) {
                keys[i] = report[3 + i];
            }
            /* Emit newly pressed keys */
            for (int i = 0; i < 6; i++) {
                uint8_t k = keys[i];
                if (k != 0 && !key_in_arr(k, g_prev_keys)) {
                    printf("{\"type\":\"key_down\",\"ts\":%lld,\"mod\":%u,\"code\":%u,\"combo\":\"m%02x_k%02x\"}\n",
                           ts, mod, k, mod, k);
                }
            }
            /* Emit released keys */
            for (int i = 0; i < 6; i++) {
                uint8_t k = g_prev_keys[i];
                if (k != 0 && !key_in_arr(k, keys)) {
                    printf("{\"type\":\"key_up\",\"ts\":%lld,\"mod\":%u,\"code\":%u,\"combo\":\"m%02x_k%02x\"}\n",
                           ts, g_prev_mod, k, g_prev_mod, k);
                }
            }
            g_prev_mod = mod;
            memcpy(g_prev_keys, keys, 6);
        } else if (reportID == 0x03 && reportLength >= 3) {
            /* Consumer control: [id, lo, hi] */
            uint16_t usage = (uint16_t)report[1] | ((uint16_t)report[2] << 8);
            if (usage != 0 && usage != g_prev_consumer) {
                const char *action = "unknown";
                if (usage == 0x00e9) action = "vol_up";
                else if (usage == 0x00ea) action = "vol_down";
                else if (usage == 0x00e2) action = "mute";
                printf("{\"type\":\"knob\",\"ts\":%lld,\"usage\":%u,\"action\":\"%s\"}\n",
                       ts, usage, action);
            }
            g_prev_consumer = usage;
        }
    } else if (ctx->usagePage == 0xff00) {
        printf("{\"type\":\"vendor_in\",\"ts\":%lld,\"reportId\":%u,\"len\":%ld,\"hex\":",
               ts, reportID, (long)reportLength);
        emit_hex(report, reportLength);
        printf("}\n");
    }

    fflush(stdout);
}

static int hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static void handle_stdin_line(const char *line) {
    /* Expected command: SEND <reportIdHex> <byte0Hex> <byte1Hex> ... */
    if (strncmp(line, "SEND ", 5) != 0) return;
    if (!g_vendor_dev) {
        printf("{\"type\":\"vendor_out\",\"ok\":false,\"error\":\"vendor interface not open\"}\n");
        fflush(stdout);
        return;
    }

    uint8_t buf[64];
    memset(buf, 0, sizeof(buf));
    size_t idx = 0;

    const char *p = line + 5;
    while (*p && idx < sizeof(buf)) {
        while (*p == ' ' || *p == '\t' || *p == ',') p++;
        if (!*p || *p == '\n' || *p == '\r') break;
        int hi = hex_val(p[0]);
        int lo = p[1] ? hex_val(p[1]) : -1;
        if (hi < 0 || lo < 0) break;
        buf[idx++] = (uint8_t)((hi << 4) | lo);
        p += 2;
    }

    if (idx == 0) {
        printf("{\"type\":\"vendor_out\",\"ok\":false,\"error\":\"no bytes parsed\"}\n");
        fflush(stdout);
        return;
    }

    uint8_t reportId = buf[0];
    size_t sendLen = g_vendor_max_out > 0 && g_vendor_max_out <= sizeof(buf) ? g_vendor_max_out : 64;
    IOReturn r = IOHIDDeviceSetReport(g_vendor_dev, kIOHIDReportTypeOutput, reportId, buf, (CFIndex)sendLen);
    printf("{\"type\":\"vendor_out\",\"ok\":%s,\"status\":\"0x%08x\",\"len\":%zu,\"hex\":",
           r == kIOReturnSuccess ? "true" : "false", (unsigned)r, sendLen);
    emit_hex(buf, (CFIndex)sendLen);
    printf("}\n");
    fflush(stdout);
}

static void stdin_cb(CFSocketRef s, CFSocketCallBackType type, CFDataRef addr, const void *data, void *info) {
    char buf[1024];
    ssize_t n = read(STDIN_FILENO, buf, sizeof(buf) - 1);
    if (n <= 0) {
        CFRunLoopStop(CFRunLoopGetCurrent());
        return;
    }
    buf[n] = '\0';
    char *save = NULL;
    char *line = strtok_r(buf, "\n", &save);
    while (line) {
        handle_stdin_line(line);
        line = strtok_r(NULL, "\n", &save);
    }
}

static CFDictionaryRef make_match_dict(int vid, int pid) {
    CFNumberRef vidNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &vid);
    CFNumberRef pidNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &pid);
    CFMutableDictionaryRef match = CFDictionaryCreateMutable(
        kCFAllocatorDefault, 2,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(match, CFSTR(kIOHIDVendorIDKey), vidNum);
    CFDictionarySetValue(match, CFSTR(kIOHIDProductIDKey), pidNum);
    CFRelease(vidNum);
    CFRelease(pidNum);
    return match;
}

int main(void) {
    IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!mgr) {
        printf("{\"type\":\"error\",\"msg\":\"Failed to create IOHIDManager\"}\n");
        fflush(stdout);
        return 1;
    }

    /* Match both wired (0x514c:0x8850) and wireless dongle (0x4c4a:0x4155) */
    CFDictionaryRef m1 = make_match_dict(0x514c, 0x8850);
    CFDictionaryRef m2 = make_match_dict(0x4c4a, 0x4155);
    const void *matches[2] = { m1, m2 };
    CFArrayRef matchArr = CFArrayCreate(kCFAllocatorDefault, matches, 2, &kCFTypeArrayCallBacks);
    IOHIDManagerSetDeviceMatchingMultiple(mgr, matchArr);
    CFRelease(matchArr);
    CFRelease(m1);
    CFRelease(m2);

    CFSetRef devs = IOHIDManagerCopyDevices(mgr);
    if (!devs || CFSetGetCount(devs) == 0) {
        printf("{\"type\":\"status\",\"connected\":false,\"msg\":\"Device (0x514c:0x8850 or 0x4c4a:0x4155) not found\"}\n");
        fflush(stdout);
        if (devs) CFRelease(devs);
        CFRelease(mgr);
        return 1;
    }

    CFIndex count = CFSetGetCount(devs);
    const void **arr = calloc((size_t)count, sizeof(void *));
    CFSetGetValues(devs, arr);

    int kbd_ok = 0, vendor_ok = 0;
    uint32_t activeVid = 0, activePid = 0;
    for (CFIndex i = 0; i < count; i++) {
        IOHIDDeviceRef dev = (IOHIDDeviceRef)arr[i];
        uint32_t up = get_int_prop(dev, CFSTR(kIOHIDPrimaryUsagePageKey));
        uint32_t u = get_int_prop(dev, CFSTR(kIOHIDPrimaryUsageKey));
        uint32_t maxIn = get_int_prop(dev, CFSTR(kIOHIDMaxInputReportSizeKey));
        uint32_t maxOut = get_int_prop(dev, CFSTR(kIOHIDMaxOutputReportSizeKey));
        activeVid = get_int_prop(dev, CFSTR(kIOHIDVendorIDKey));
        activePid = get_int_prop(dev, CFSTR(kIOHIDProductIDKey));

        IOReturn r = IOHIDDeviceOpen(dev, kIOHIDOptionsTypeNone);
        if (r == kIOReturnSuccess) {
            DevCtx *ctx = calloc(1, sizeof(DevCtx));
            ctx->usagePage = up;
            ctx->usage = u;
            ctx->bufSize = maxIn > 0 ? (CFIndex)maxIn : 64;
            ctx->buf = calloc((size_t)ctx->bufSize, 1);
            IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
            IOHIDDeviceRegisterInputReportCallback(dev, ctx->buf, ctx->bufSize, report_cb, ctx);
            if (up == 0xff00) {
                g_vendor_dev = dev;
                g_vendor_max_out = maxOut > 0 ? maxOut : 64;
                vendor_ok = 1;
            } else if (up == 0x0001 && u == 0x06) {
                g_kbd_dev = dev;
                kbd_ok = 1;
            }
        }
    }
    free(arr);

    printf("{\"type\":\"status\",\"connected\":true,\"vid\":\"0x%04x\",\"pid\":\"0x%04x\",\"vendorOk\":%s,\"kbdOk\":%s,\"vendorMaxOut\":%u}\n",
           activeVid, activePid, vendor_ok ? "true" : "false", kbd_ok ? "true" : "false", g_vendor_max_out);
    fflush(stdout);

    CFSocketRef stdinSock = CFSocketCreateWithNative(
        kCFAllocatorDefault, STDIN_FILENO, kCFSocketReadCallBack, stdin_cb, NULL);
    CFRunLoopSourceRef stdinSrc = CFSocketCreateRunLoopSource(kCFAllocatorDefault, stdinSock, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), stdinSrc, kCFRunLoopDefaultMode);

    CFRunLoopRun();

    CFRelease(stdinSrc);
    CFRelease(stdinSock);
    CFRelease(devs);
    CFRelease(mgr);
    return 0;
}
