// MIT OR Apache-2.0
// A local host for the built plug-in. No registration with coreaudiod.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <limits>
#include <vector>

constexpr size_t channels = 40;

int main(int argc, char** argv) {
    assert(argc == 2 || (argc == 3 && std::strcmp(argv[2], "--frames") == 0));
    auto url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<UInt8*>(argv[1]),
                                                      std::strlen(argv[1]), true);
    auto bundle = CFPlugInCreate(nullptr, url);
    assert(bundle);
    const auto types = CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, bundle);
    assert(types && CFArrayGetCount(types) == 1);
    auto factory = static_cast<CFUUIDRef>(CFArrayGetValueAtIndex(types, 0));
    auto object = CFPlugInInstanceCreate(nullptr, factory, kAudioServerPlugInTypeUUID);
    assert(object);
    AudioServerPlugInDriverRef d = nullptr;
    auto raw = static_cast<AudioServerPlugInDriverRef>(object);
    assert((*raw)->QueryInterface(raw, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),
                                  reinterpret_cast<void**>(&d)) == S_OK);
    AudioServerPlugInHostInterface host {};
    auto& api = **d;
    assert(!api.Initialize(d, &host));
    auto read = [&](AudioObjectID id, UInt32 key, auto& result, UInt32 scope = kAudioObjectPropertyScopeGlobal) {
        AudioObjectPropertyAddress a {key, scope, 0};
        assert(api.HasProperty(d, id, 0, &a));
        UInt32 n = 0;
        assert(!api.GetPropertyDataSize(d, id, 0, &a, 0, nullptr, &n));
        assert(n == sizeof(result));
        assert(!api.GetPropertyData(d, id, 0, &a, 0, nullptr, n, &n, &result));
        assert(n == sizeof(result));
    };
    AudioObjectID dev, input, output;
    read(kAudioObjectPlugInObject, kAudioPlugInPropertyDeviceList, dev);
    read(dev, kAudioDevicePropertyStreams, input, kAudioObjectPropertyScopeInput);
    read(dev, kAudioDevicePropertyStreams, output, kAudioObjectPropertyScopeOutput);
    assert(input != output);
    CFStringRef name = nullptr;
    read(dev, kAudioObjectPropertyName, name);
    assert(CFEqual(name, CFSTR("DriftNet SP-16")));
    CFRelease(name);
    CFStringRef uid = nullptr;
    read(dev, kAudioDevicePropertyDeviceUID, uid);
    assert(CFEqual(uid, CFSTR("com.hdslave.DriftNet.device")));
    const AudioObjectPropertyAddress translate {kAudioPlugInPropertyTranslateUIDToDevice,
                                                kAudioObjectPropertyScopeGlobal, 0};
    AudioObjectID resolved = kAudioObjectUnknown;
    UInt32 bytes = 0;
    assert(!api.GetPropertyData(d, kAudioObjectPlugInObject, 0, &translate, sizeof(uid), &uid,
                                sizeof(resolved), &bytes, &resolved));
    assert(bytes == sizeof(resolved) && resolved == dev);
    CFStringRef outputName = nullptr;
    read(resolved, kAudioObjectPropertyName, outputName, kAudioObjectPropertyScopeOutput);
    assert(CFEqual(outputName, CFSTR("DriftNet SP-16")));
    CFRelease(outputName);
    CFRelease(uid);
    // Channel names are exposed on the device channel elements in both scopes.
    auto checkChannelName = [&](UInt32 scope, UInt32 element, CFStringRef want) {
        AudioObjectPropertyAddress a {kAudioObjectPropertyElementName, scope, element};
        assert(api.HasProperty(d, dev, 0, &a));
        UInt32 n = 0;
        assert(!api.GetPropertyDataSize(d, dev, 0, &a, 0, nullptr, &n));
        assert(n == sizeof(CFStringRef));
        CFStringRef got = nullptr;
        assert(!api.GetPropertyData(d, dev, 0, &a, 0, nullptr, n, &n, &got));
        assert(n == sizeof(got) && got && CFEqual(got, want));
        CFRelease(got);
    };
    static const char* const groups[] = {"Master", "FX Return", "Phones", "Ext Input"};
    for (UInt32 c = 1; c <= channels; ++c) {
        char text[32] {};
        if (c <= 32)
            std::snprintf(text, sizeof(text), "Track %u %s", (c + 1) / 2, c % 2 ? "L" : "R");
        else
            std::snprintf(text, sizeof(text), "%s %s", groups[(c - 33) / 2], c % 2 ? "L" : "R");
        CFStringRef expected = CFStringCreateWithCString(nullptr, text, kCFStringEncodingUTF8);
        assert(expected);
        checkChannelName(kAudioObjectPropertyScopeInput, c, expected);
        checkChannelName(kAudioObjectPropertyScopeOutput, c, expected);
        CFRelease(expected);
    }
    const AudioObjectPropertyAddress noMain {kAudioObjectPropertyElementName, kAudioObjectPropertyScopeInput,
                                             kAudioObjectPropertyElementMain};
    const AudioObjectPropertyAddress noExtra {kAudioObjectPropertyElementName, kAudioObjectPropertyScopeInput,
                                              channels + 1};
    assert(!api.HasProperty(d, dev, 0, &noMain));
    assert(!api.HasProperty(d, dev, 0, &noExtra));
    for (auto stream : {input, output}) {
        AudioStreamBasicDescription fmt {};
        read(stream, kAudioStreamPropertyVirtualFormat, fmt);
        assert(fmt.mSampleRate == 48000 && fmt.mChannelsPerFrame == channels && fmt.mBytesPerFrame == channels * sizeof(float));
        assert(fmt.mFormatID == kAudioFormatLinearPCM && fmt.mFormatFlags == kAudioFormatFlagsNativeFloatPacked);
    }
    // DAWs may explicitly set the current rate when opening either side.
    auto checkRate = [&] {
        for (auto scope : {kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyScopeInput,
                           kAudioObjectPropertyScopeOutput}) {
            const AudioObjectPropertyAddress a {kAudioDevicePropertyNominalSampleRate, scope, 0};
            Boolean writable = false;
            assert(!api.IsPropertySettable(d, dev, 0, &a, &writable) && writable);
            auto setRate = [&](Float64 rate, UInt32 bytes = sizeof(Float64)) {
                return api.SetPropertyData(d, dev, 0, &a, 0, nullptr, bytes, &rate);
            };
            assert(!setRate(48000));
            assert(setRate(48000, sizeof(Float32)) == kAudioHardwareBadPropertySizeError);
            for (Float64 rate : {44100., 96000., std::numeric_limits<Float64>::quiet_NaN()})
                assert(setRate(rate) == kAudioHardwareIllegalOperationError);
            Float64 current = 0;
            read(dev, a.mSelector, current, scope);
            assert(current == 48000);
            AudioValueRange available {};
            read(dev, kAudioDevicePropertyAvailableNominalSampleRates, available, scope);
            assert(available.mMinimum == current && available.mMaximum == current);
        }
    };
    checkRate();
    assert(!api.StartIO(d, dev, 100));
    assert(!api.StartIO(d, dev, 200));
    Float64 sample;
    UInt64 ticks, seed;
    assert(!api.GetZeroTimeStamp(d, dev, 100, &sample, &ticks, &seed));
    assert(std::isfinite(sample) && ticks && seed);
    constexpr auto put = kAudioServerPlugInIOOperationWriteMix;
    constexpr auto get = kAudioServerPlugInIOOperationReadInput;
    for (auto op : {put, get}) {
        Boolean yes = false, inplace = false;
        assert(!api.WillDoIOOperation(d, dev, 100, op, &yes, &inplace));
        assert(yes && inplace);
    }
    AudioServerPlugInIOCycleInfo cycle {};
    if (argc == 3) {
        // One 64-frame callback of separation between host writes and reads.
        // A receiver test writes 3750 callbacks at its own width: 16, 22 or
        // 40 channels. Narrower sources fill the low channels and leave the
        // rest of each device frame silent, as the receiver does.
        std::vector<float> stream;
        std::array<float, 4096> chunk;
        for (size_t n; (n = std::fread(chunk.data(), sizeof(float), chunk.size(), stdin)) > 0;)
            stream.insert(stream.end(), chunk.begin(), chunk.begin() + n);
        constexpr size_t blocks = 3750;
        const size_t width = stream.size() / (blocks * 64);
        assert(width == 16 || width == 22 || width == channels);
        assert(stream.size() == blocks * 64 * width);
        std::array<float, 64 * channels> incoming, previous {}, received;
        for (size_t block = 0; block < blocks; ++block) {
            incoming.fill(0);
            for (size_t frame = 0; frame < 64; ++frame)
                std::copy_n(stream.data() + (block * 64 + frame) * width, width,
                            incoming.data() + frame * channels);
            cycle.mOutputTime.mSampleTime = double(block * 64);
            cycle.mInputTime.mSampleTime = cycle.mOutputTime.mSampleTime - 64;
            assert(!api.DoIOOperation(d, dev, output, 100, put, 64, &cycle, incoming.data(), nullptr));
            assert(!api.DoIOOperation(d, dev, input, 200, get, 64, &cycle, received.data(), nullptr));
            assert(received == previous);
            previous = incoming;
        }
        cycle.mInputTime = cycle.mOutputTime;
        assert(!api.DoIOOperation(d, dev, input, 200, get, 64, &cycle, received.data(), nullptr));
        assert(received == previous);
        std::printf("PASS  network to DriftNet SP-16   %zu-channel source   %zu complete device callbacks   %zu matching samples\n",
                    width, blocks, blocks * received.size());
    }
    unsigned long long words = 0;
    for (const auto n : {32u, 64u, 128u, 256u, 512u, 1024u}) {
        std::vector<float> src(n * channels), dest(n * channels);
        for (unsigned i = 0; i < 250; ++i) {
            cycle.mOutputTime.mSampleTime += n;
            cycle.mInputTime = cycle.mOutputTime;
            for (size_t j = 0; j < src.size(); ++j)
                src[j] = float((j + 41 * i) % 65536 + 1) / 65536;
            assert(!api.DoIOOperation(d, dev, output, 100, put, n, &cycle, src.data(), nullptr));
            if (i == 0) {
                checkRate();
                UInt64 runningSeed = 0;
                assert(!api.GetZeroTimeStamp(d, dev, 100, &sample, &ticks, &runningSeed));
                assert(runningSeed == seed);
            }
            assert(!api.DoIOOperation(d, dev, input, 200, get, n, &cycle, dest.data(), nullptr));
            assert(src == dest);
            words += dest.size();
            cycle.mInputTime.mSampleTime -= 16384;
            assert(!api.DoIOOperation(d, dev, input, 200, get, n, &cycle, dest.data(), nullptr));
            for (float x : dest) assert(x == 0);
        }
    }
    std::puts("PASS  48 kHz reselected before and during I/O without resetting the clock or losing audio");
    // Check that a partial callback clears gaps without touching any of
    // the adjacent matching frames, including leading and trailing gaps.
    const double mixedStart = cycle.mOutputTime.mSampleTime + 32768;
    std::array<float, channels> frame;
    frame.fill(0.5f);
    for (const auto offset : {1, 4}) {
        cycle.mOutputTime.mSampleTime = mixedStart + offset;
        assert(!api.DoIOOperation(d, dev, output, 100, put, 1, &cycle, frame.data(), nullptr));
    }
    std::array<float, 6 * channels> mixed;
    mixed.fill(1.0f);
    cycle.mInputTime.mSampleTime = mixedStart;
    assert(!api.DoIOOperation(d, dev, input, 200, get, 6, &cycle, mixed.data(), nullptr));
    for (size_t i = 0; i < mixed.size(); ++i)
        assert(mixed[i] == (i / channels == 1 || i / channels == 4 ? 0.5f : 0.0f));

    assert(!api.StopIO(d, dev, 100));
    assert(!api.StopIO(d, dev, 200));
    assert(!api.StartIO(d, dev, 300));
    std::array<float, channels> silence;
    silence.fill(1);
    cycle.mInputTime = cycle.mOutputTime;
    assert(!api.DoIOOperation(d, dev, input, 300, get, 1, &cycle, silence.data(), nullptr));
    for (float x : silence) assert(x == 0);
    UInt64 newSeed = 0;
    assert(!api.GetZeroTimeStamp(d, dev, 300, &sample, &ticks, &newSeed) && newSeed != seed);
    assert(!api.StopIO(d, dev, 300));
    api.Release(d);
    api.Release(raw);
    CFRelease(types);
    CFRelease(bundle);
    CFRelease(url);
    std::printf("PASS  DriftNet SP-16   48 kHz   40 channels   %llu matching samples   32–1024 frames   stale slots and restart silent\n", words);
}
