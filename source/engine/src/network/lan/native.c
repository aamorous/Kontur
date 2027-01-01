#include "native.h"
#include <stddef.h>

#if defined(__linux__) || defined(__APPLE__)
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <string.h>

const char *ke_private_ipv4(void) {
    struct ifaddrs *addresses = NULL;
    static _Thread_local char text[INET_ADDRSTRLEN];
    if (getifaddrs(&addresses) != 0)
        return NULL;
    int best = 0;
    for (const struct ifaddrs *it = addresses; it; it = it->ifa_next) {
        if (!it->ifa_addr || it->ifa_addr->sa_family != AF_INET || !it->ifa_name)
            continue;
        const struct sockaddr_in *addr = (const struct sockaddr_in *)it->ifa_addr;
        const unsigned ip = ntohl(addr->sin_addr.s_addr);
        if ((ip >> 24) != 10 && (ip >> 16) != 0xc0a8 && (ip >> 20) != 0xac1)
            continue;
        int score = !strncmp(it->ifa_name, "wl", 2) ? 3 :
                    (!strncmp(it->ifa_name, "en", 2) || !strncmp(it->ifa_name, "eth", 3)) ? 2 : 1;
        if (score > best && inet_ntop(AF_INET, &addr->sin_addr, text, sizeof(text)))
            best = score;
    }
    freeifaddrs(addresses);
    return best ? text : NULL;
}
#else
const char *ke_private_ipv4(void) { return NULL; }
#endif
