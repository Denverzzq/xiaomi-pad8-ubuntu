// Minimal static finger-only live driver using piano-thp's exact C++20 pipeline
// (no libsystemd dependency, for Stage 2b RAM diagnostic verification).
#include "calibration.hpp"
#include "input.hpp"
#include "live_pipeline.hpp"
#include "orientation.hpp"
#include "panel.hpp"
#include "stream.hpp"
#include <array>
#include <cerrno>
#include <csignal>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <iostream>
#include <poll.h>
#include <span>
#include <stdexcept>
#include <string>
#include <sys/stat.h>
#include <system_error>
#include <time.h>
#include <unistd.h>
#include <vector>

namespace {
volatile std::sig_atomic_t running = 1;
void stop(int) { running = 0; }
uint64_t bootTimeNs() {
    timespec value{};
    if (clock_gettime(CLOCK_BOOTTIME, &value) < 0)
        throw std::system_error(errno, std::generic_category(), "clock_gettime");
    return static_cast<uint64_t>(value.tv_sec) * 1000000000ULL + value.tv_nsec;
}
}

int main(int argc, char **argv) {
    if (argc < 3) {
        std::cerr << "Usage: yupei-thp-finger CALIBRATION.json /dev/nvt-thp-SPI_DEVICE [seconds]\n";
        return 2;
    }
    int fd = -1;
    try {
        int max_seconds = (argc >= 4) ? std::stoi(argv[3]) : 0;
        const char *debug_env = std::getenv("YUPEI_THP_DEBUG");
        const bool debug_log = (debug_env != nullptr && debug_env[0] != '\0' &&
                                std::strcmp(debug_env, "0") != 0);
        const auto file = nvt::readCalibrationFile(argv[1]);
        const auto &calibration = file.calibration;
        const auto panel_identity = nvt::readPanelVendor(argv[2]);
        const auto vendor = panel_identity.vendor;
        std::cout << nvt::describePanel(panel_identity) << std::endl;
        if (const auto mismatch = nvt::calibrationMismatch(vendor, file.project_vendor_id))
            std::cerr << "THP calibration error: " << *mismatch << std::endl;
        const auto panel = nvt::panelAxes(calibration);
        nvt::UInputTouch touch(panel.width, panel.height);
        std::vector<nvt::Slot> panel_slots;
        uint64_t contact_events = 0;
        bool contacts_active = false;
        nvt::LivePipeline pipeline(calibration, [&](auto slots) {
            nvt::panelSlots(slots, calibration, vendor, panel_slots, file.invert_y);
            touch.report(panel_slots);
            contacts_active = !panel_slots.empty();
            if (contacts_active) {
                ++contact_events;
                if (debug_log && (contact_events <= 15 || (contact_events % 30) == 0)) {
                    std::cout << "TOUCH count=" << panel_slots.size()
                              << " x=" << panel_slots[0].contact.x << " y=" << panel_slots[0].contact.y << '\n';
                }
            }
        });
        nvt::StreamReader reader;
        std::signal(SIGINT, stop);
        std::signal(SIGTERM, stop);
        fd = open(argv[2], O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0)
            throw std::system_error(errno, std::generic_category(), "open THP stream");
        std::cout << "THP_OPENED input=" << touch.sysname()
                  << " width=" << panel.width << " height=" << panel.height << std::endl;
        std::array<uint8_t, 16384> bytes{};
        const uint64_t start_ns = bootTimeNs();
        uint64_t last_rx_ns = 0;
        while (running) {
            const uint64_t now_ns = bootTimeNs();
            if (max_seconds > 0 && (now_ns - start_ns) >= static_cast<uint64_t>(max_seconds) * 1000000000ULL)
                break;
            int timeout_ms = -1;
            if (max_seconds > 0 || contacts_active ||
                (last_rx_ns != 0 && (now_ns - last_rx_ns) < 250000000ULL)) {
                timeout_ms = 20;
            }
            pollfd pfd{fd, POLLIN, 0};
            const int r = poll(&pfd, 1, timeout_ms);
            if (r < 0) {
                if (errno == EINTR) continue;
                throw std::system_error(errno, std::generic_category(), "poll THP stream");
            }
            if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))
                throw std::runtime_error("THP stream failed or removed");
            if (pfd.revents & POLLIN) {
                const ssize_t n = read(fd, bytes.data(), bytes.size());
                if (n < 0) {
                    if (errno != EAGAIN && errno != EINTR)
                        throw std::system_error(errno, std::generic_category(), "read THP stream");
                } else if (n == 0) {
                    break;
                } else {
                    const uint64_t rx_ns = bootTimeNs();
                    last_rx_ns = rx_ns;
                    reader.feed(std::span(bytes.data(), n), [&](const auto &record) {
                        pipeline.feed(record, rx_ns);
                    });
                }
            }
            pipeline.expire(bootTimeNs());
        }
        pipeline.reset();
        const auto &s = pipeline.stats;
        std::cout << "THP_STATS records=" << s.records << " fingers=" << s.fingers
                  << " pen_frames=" << s.pen_frames << " other=" << s.other_types
                  << " invalid=" << s.invalid << " disc=" << s.discontinuities
                  << " baselines=" << s.baselines << " processed=" << s.processed
                  << " stalls=" << s.stalls << " stale=" << s.stale
                  << " contact_events=" << contact_events << std::endl;
        close(fd);
        return 0;
    } catch (const std::exception &e) {
        if (fd >= 0) close(fd);
        std::cerr << "THP_ERR: " << e.what() << std::endl;
        return 1;
    }
}
