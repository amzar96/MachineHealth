#include <mach/mach.h>
#include <mach/mach_host.h>
#include <mach/vm_statistics.h>
#include <sys/sysctl.h>
#include <sys/mount.h>
#include <sys/time.h>
#include <sys/resource.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <fcntl.h>
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>

typedef struct { uint64_t user, system, idle, nice; } MhCpuTicks;
typedef struct { uint64_t total, free, active, inactive, wired, compressed, purgeable, speculative, swap_total, swap_used, page_size; } MhMemory;
typedef struct { uint64_t used, total, free; } MhDisk;
typedef struct { uint64_t rx, tx; } MhNet;
typedef struct {
    int32_t present, percent, charging, charged, cycle_count, time_remaining_min, condition;
    int32_t design_capacity, max_capacity, current_capacity;
} MhBattery;

int32_t mh_cpu_ticks(MhCpuTicks *out) {
    host_cpu_load_info_data_t info;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, (host_info_t)&info, &count) != KERN_SUCCESS) return 0;
    out->user = info.cpu_ticks[CPU_STATE_USER];
    out->system = info.cpu_ticks[CPU_STATE_SYSTEM];
    out->idle = info.cpu_ticks[CPU_STATE_IDLE];
    out->nice = info.cpu_ticks[CPU_STATE_NICE];
    return 1;
}

int32_t mh_memory(MhMemory *out) {
    memset(out, 0, sizeof(*out));
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &count) != KERN_SUCCESS) return 0;
    uint64_t page = 16384u;
    size_t psz = sizeof(page);
    if (sysctlbyname("hw.pagesize", &page, &psz, NULL, 0) != 0) { page = 16384u; }
    out->page_size = page;
    out->free = (uint64_t)vm.free_count * page;
    out->active = (uint64_t)vm.active_count * page;
    out->inactive = (uint64_t)vm.inactive_count * page;
    out->wired = (uint64_t)vm.wire_count * page;
    out->compressed = (uint64_t)vm.compressor_page_count * page;
    out->purgeable = (uint64_t)vm.purgeable_count * page;
    out->speculative = (uint64_t)vm.speculative_count * page;
    uint64_t total = 0;
    size_t tsz = sizeof(total);
    sysctlbyname("hw.memsize", &total, &tsz, NULL, 0);
    out->total = total;
    struct xsw_usage swap;
    size_t ssz = sizeof(swap);
    memset(&swap, 0, sizeof(swap));
    if (sysctlbyname("vm.swapusage", &swap, &ssz, NULL, 0) == 0) {
        out->swap_total = swap.xsu_total;
        out->swap_used = swap.xsu_used;
    }
    return 1;
}

int32_t mh_memory_pressure(void) {
    int32_t level = 1;
    size_t sz = sizeof(level);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &sz, NULL, 0) != 0) return 1;
    return level;
}

int32_t mh_disk(MhDisk *out) {
    struct statfs st;
    if (statfs("/", &st) != 0) { return 0; }
    out->total = (uint64_t)st.f_blocks * (uint64_t)st.f_bsize;
    out->free = (uint64_t)st.f_bavail * (uint64_t)st.f_bsize;
    out->used = out->total - out->free;
    return 1;
}

int32_t mh_net(MhNet *out) {
    out->rx = 0;
    out->tx = 0;
    struct ifaddrs *ifs = NULL;
    if (getifaddrs(&ifs) != 0) { return 0; }
    uint64_t rx = 0, tx = 0;
    for (struct ifaddrs *i = ifs; i != NULL; i = i->ifa_next) {
        if (i->ifa_data == NULL || i->ifa_name == NULL || i->ifa_addr == NULL) { continue; }
        if (i->ifa_addr->sa_family != AF_LINK) { continue; }
        if (!(i->ifa_flags & IFF_UP) || (i->ifa_flags & IFF_LOOPBACK)) { continue; }
        if (strncmp(i->ifa_name, "awdl", 4) == 0 || strncmp(i->ifa_name, "llw", 3) == 0 || strncmp(i->ifa_name, "utun", 4) == 0 || strncmp(i->ifa_name, "bridge", 6) == 0 || strncmp(i->ifa_name, "XHC", 3) == 0) { continue; }
        struct if_data *d = (struct if_data *)i->ifa_data;
        rx += (uint64_t)d->ifi_ibytes;
        tx += (uint64_t)d->ifi_obytes;
    }
    freeifaddrs(ifs);
    out->rx = rx;
    out->tx = tx;
    return 1;
}

static int dict_int(CFDictionaryRef d, CFStringRef key, int fallback) {
    CFTypeRef v = CFDictionaryGetValue(d, key);
    if (v == NULL || CFGetTypeID(v) != CFNumberGetTypeID()) { return fallback; }
    int n = fallback;
    CFNumberGetValue((CFNumberRef)v, kCFNumberIntType, &n);
    return n;
}

static int dict_bool(CFDictionaryRef d, CFStringRef key, int fallback) {
    CFTypeRef v = CFDictionaryGetValue(d, key);
    if (v == NULL || CFGetTypeID(v) != CFBooleanGetTypeID()) { return fallback; }
    return CFBooleanGetValue((CFBooleanRef)v) ? 1 : 0;
}

int32_t mh_battery(MhBattery *out) {
    memset(out, 0, sizeof(*out));
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (svc == 0) { return 0; }
    CFMutableDictionaryRef props = NULL;
    if (IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) != KERN_SUCCESS || props == NULL) {
        IOObjectRelease(svc);
        return 0;
    }
    int cur = dict_int(props, CFSTR("CurrentCapacity"), 0);
    int max = dict_int(props, CFSTR("MaxCapacity"), 100);
    int design = dict_int(props, CFSTR("DesignCapacity"), 0);
    int pct = max > 0 ? (cur * 100) / max : 0;
    if (pct > 100) { pct = 100; }
    if (pct < 0) { pct = 0; }
    out->present = 1;
    out->percent = pct;
    out->charging = dict_bool(props, CFSTR("IsCharging"), 0);
    out->charged = dict_bool(props, CFSTR("FullyCharged"), 0);
    out->cycle_count = dict_int(props, CFSTR("CycleCount"), 0);
    int rem = dict_int(props, CFSTR("TimeRemaining"), 0);
    out->time_remaining_min = rem > 0 ? rem : 0;
    static const char *want[3] = { "Good", "Fair", "Poor" };
    int cond = 0;
    CFTypeRef cv = CFDictionaryGetValue(props, CFSTR("BatteryHealthCondition"));
    char buf[64] = "";
    if (cv != NULL && CFGetTypeID(cv) == CFStringGetTypeID()) {
        if (CFStringGetCString((CFStringRef)cv, buf, sizeof(buf), kCFStringEncodingUTF8)) {
            if (strstr(buf, "Fair") != NULL) { cond = 1; }
            else if (strstr(buf, "Poor") != NULL || strstr(buf, "Service") != NULL) { cond = 2; }
        }
    }
    (void)want;
    out->condition = cond;
    out->design_capacity = design;
    out->max_capacity = max;
    out->current_capacity = cur;
    CFRelease(props);
    IOObjectRelease(svc);
    return 1;
}

static char g_model[256] = "Mac";
static char g_chip[256] = "Apple Silicon";
static char g_osver[128] = "macOS";
static uint64_t g_memsize = 0;
static int32_t g_logical = 0;
static int32_t g_physical = 0;
static uint64_t g_pagesize = 16384u;

static void read_str(const char *key, char *out, size_t cap) {
    size_t sz = cap;
    if (sysctlbyname(key, out, &sz, NULL, 0) != 0 || sz == 0) {
        if (cap > 0) { out[0] = 0; }
        return;
    }
    out[cap - 1] = 0;
}

static void read_int(const char *key, void *out, size_t sz) {
    if (sysctlbyname(key, out, &sz, NULL, 0) != 0) { return; }
}

void mh_init_specs(void) {
    read_str("hw.model", g_model, sizeof(g_model));
    read_str("machdep.cpu.brand_string", g_chip, sizeof(g_chip));
    read_str("kern.osproductversion", g_osver, sizeof(g_osver));
    read_int("hw.memsize", &g_memsize, sizeof(g_memsize));
    read_int("hw.logicalcpu", &g_logical, sizeof(g_logical));
    read_int("hw.physicalcpu", &g_physical, sizeof(g_physical));
    read_int("hw.pagesize", &g_pagesize, sizeof(g_pagesize));
    if (g_model[0] == 0) { strcpy(g_model, "Mac"); }
    if (g_chip[0] == 0) { strcpy(g_chip, "Apple Silicon"); }
    if (g_osver[0] == 0) { strcpy(g_osver, "macOS"); }
    if (g_pagesize == 0) { g_pagesize = 16384u; }
}

const char *mh_model(void) { return g_model; }
const char *mh_chip(void) { return g_chip; }
const char *mh_os_version(void) { return g_osver; }
uint64_t mh_physical_memory(void) { return g_memsize; }
int32_t mh_core_count(void) { return g_logical; }
int32_t mh_physical_cores(void) { return g_physical; }
uint64_t mh_pagesize(void) { return g_pagesize; }

double mh_uptime(void) {
    struct timeval bt;
    size_t sz = sizeof(bt);
    if (sysctlbyname("kern.boottime", &bt, &sz, NULL, 0) != 0 || bt.tv_sec == 0) { return 0.0; }
    return (double)time(NULL) - (double)bt.tv_sec;
}

typedef struct { double one, five, fifteen; } MhLoad;
MhLoad mh_load(void) {
    double l[3] = { 0.0, 0.0, 0.0 };
    getloadavg(l, 3);
    MhLoad out = { l[0], l[1], l[2] };
    return out;
}

int32_t mh_read(int32_t fd, char *buf, unsigned long n) { return (int32_t)read(fd, buf, (size_t)n); }
int32_t mh_write(int32_t fd, const char *buf, unsigned long n) { return (int32_t)write(fd, buf, (size_t)n); }
int32_t mh_pipe(int32_t fds[2]) { return pipe(fds); }

int32_t mh_nonblock(int32_t fd) { int flags = fcntl(fd, F_GETFL, 0); if (flags < 0) return -1; return fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 ? 0 : -1; }
