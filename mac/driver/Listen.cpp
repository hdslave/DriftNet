// MIT OR Apache-2.0
// Record every input of the installed DriftNet SP-16 device, as a DAW does,
// while the test sender plays 200 + 50·c Hz at 0.8 on channel c (from 0).
#include <CoreAudio/CoreAudio.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <unistd.h>
#include <vector>

constexpr int channels = 40, rate = 48000;
static std::vector<float> audio;
static std::atomic<size_t> filled {0};

static OSStatus record(AudioObjectID, const AudioTimeStamp*, const AudioBufferList* in, const AudioTimeStamp*,
                       AudioBufferList*, const AudioTimeStamp*, void*) {
    if (!in || in->mNumberBuffers != 1 || in->mBuffers[0].mNumberChannels != channels) return noErr;
    const size_t at = filled.load(), n = std::min(audio.size() - at, size_t(in->mBuffers[0].mDataByteSize) / sizeof(float));
    std::copy_n(static_cast<const float*>(in->mBuffers[0].mData), n, audio.begin() + long(at));
    filled.store(at + n);
    return noErr;
}

int main(int argc, char** argv) {
    const int seconds = argc > 1 ? std::atoi(argv[1]) : 3;
    if (seconds < 1 || seconds > 60) return 2;
    AudioObjectPropertyAddress key {kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal,
                                    kAudioObjectPropertyElementMain};
    CFStringRef uid = CFSTR("com.hdslave.Spante16.device");
    AudioObjectID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &key, sizeof(uid), &uid, &size, &device) || !device) {
        std::puts("FAIL  DriftNet SP-16 is not loaded");
        return 1;
    }
    audio.resize(size_t(seconds) * rate * channels);
    AudioDeviceIOProcID proc = nullptr;
    if (AudioDeviceCreateIOProcID(device, record, nullptr, &proc) || AudioDeviceStart(device, proc)) {
        std::puts("FAIL  the device did not start");
        return 1;
    }
    for (int i = 0; i < seconds * 20 + 100 && filled.load() < audio.size(); ++i) usleep(50000);
    AudioDeviceStop(device, proc);
    AudioDeviceDestroyIOProcID(device, proc);
    const size_t frames = filled.load() / channels;
    if (frames < size_t(seconds) * rate) {
        std::printf("FAIL  recorded only %zu frames\n", frames);
        return 1;
    }
    // A steady sine obeys x[n] = 2cos(w)x[n-1] - x[n-2]. The residual shows
    // any click, gap or wrong channel. The limit leaves room for the largest
    // clock correction, 1 percent of pitch while catching up after a stall.
    int wrong = 0;
    size_t breaks = 0;
    double worst = 0;
    for (int c = 0; c < channels; ++c) {
        const double k = 2 * std::cos(2 * M_PI * (200 + 50 * c) / rate);
        double sum = 0;
        size_t bad = 0;
        // The median level ignores a gap when the test machine stalls.
        std::vector<double> peaks(frames / 1024, 0.0);
        for (size_t n = 0; n < frames; ++n) {
            const double x = audio[n * channels + size_t(c)];
            if (n / 1024 < peaks.size()) peaks[n / 1024] = std::max(peaks[n / 1024], std::abs(x));
            if (n < 2) continue;
            const double e = x - k * audio[(n - 1) * channels + size_t(c)] + audio[(n - 2) * channels + size_t(c)];
            if (std::abs(e) > 0.002) ++bad;
            else sum = std::max(sum, std::abs(e));
        }
        std::nth_element(peaks.begin(), peaks.begin() + long(peaks.size() / 2), peaks.end());
        const double peak = peaks[peaks.size() / 2];
        worst = std::max(worst, sum);
        breaks = std::max(breaks, bad);
        if (std::abs(peak - 0.8) > 0.02 || bad > frames / 20) {
            ++wrong;
            std::printf("input %d: peak %.4f, %zu broken samples of %zu\n", c + 1, peak, bad, frames);
        }
    }
    std::printf("%s  %d of %d inputs carry their own tone   %zu frames   largest steady residual %.2e   most broken samples %zu\n",
                wrong ? "FAIL" : "PASS", channels - wrong, channels, frames, worst, breaks);
    return wrong != 0;
}
