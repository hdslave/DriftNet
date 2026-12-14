# DriftNet

Record all 16 tracks from a TORAIZ SP-16 on a Mac over wired Ethernet.
DriftNet finds the sampler and receives audio over the
[SPante protocol](https://github.com/hdslave/SPante). One installer includes
DriftNet and the **DriftNet SP-16** CoreAudio device for your DAW.

**[Download DriftNet for Mac](https://github.com/hdslave/DriftNet/releases/latest)** · **[Setup and troubleshooting](mac/README.md)** · **[Build from source](#build-the-mac-package)**

The preview targets Apple silicon and macOS 14 or newer. The installer
is unsigned and unnotarized. The physical SP-16 to DAW path and AES67
interoperability still need verification.

## Listen on Mac speakers or headphones

With both devices on the same trusted network, choose **Stereo preview**
before selecting the SP-16. Check the two-channel output, start
with low volume and click **Start preview**. **Listen** lets you check the
mix or one track. Both speakers play the same signal. Click **Stop** before
changing tracks or switching to DAW routing.

## Open the SP-16 display

In DriftOS, turn on **UTILITY → DISPLAY → WEB DISPLAY**. Click **Web Display**
in DriftNet and enter the eight-digit code in your browser. You can open
the display while audio is running or on its own. If asked, choose the
sampler or enter its **BROWSER ADDRESS**. Use a trusted LAN because the
display and controls use plain HTTP. See the [display guide](mac/README.md#open-web-display).

## Record in a Mac DAW

1. Install DriftNet and restart the Mac so CoreAudio loads the device.
   Open **DriftNet** from Applications. Allow local network access.
2. Connect the SP-16 and Mac to the same trusted LAN. Wired Ethernet
   is recommended for both. Use a [DriftOS](https://github.com/hdslave/DriftOS)
   build with DriftNet Auto support. **UTILITY → AUDIO → NETWORK AUDIO**
   defaults to **AUTO**. The SP-16 advertises itself without sending audio.
3. In DriftNet, select the SP-16 under **Auto**. The app opens **DriftNet SP-16**
   and starts the stream. Check the 16 meters. Use **Silent test** to check
   a stereo device without playing audio. Stop before switching modes.
4. Set the DAW to **48 kHz**. Choose **DriftNet SP-16** as the input and your
   speakers or audio interface as the output. If your DAW has one device
   selector, [set up an Aggregate Device](mac/README.md#one-audio-device-selector).
   Assign a different DriftNet SP-16 mono input to each track, arm them and keep
   DriftNet open while recording. Route the master mix to the physical output.

Start with a 5 ms receive reserve and leave the device buffer at **Current**.
Try 128 or 64 frames, then 4 ms, only after a clean test with all tracks active.
If you hear gaps or see interruptions, try 8 or 12 ms. The reserve is only
part of total latency. See [Mac setup and validation](mac/README.md).

Audio is unencrypted. Only use Auto on a trusted network. Choose **OFF**
on the SP-16 to disable discovery and streaming. **Mac IP** and **Multicast**
remain available for networks that block discovery broadcasts.

## Build the Mac package

On macOS 14 or later with Xcode command-line tools, Rust and Python 3,
clone with submodules to fetch the exact SPante revision used by this app.

```sh
git clone --recurse-submodules https://github.com/hdslave/DriftNet.git
cd DriftNet
mac/build.sh
```

The local package is written to `out/DriftNet-<architecture>.pkg`. Local
builds use ad hoc signatures and an unsigned installer. They are for
development and have no Apple notarization. The build extracts the final
package, checks its payload and signatures, and probes the embedded audio
device in an isolated process. Run `mac/verify-package.sh` after a local
build to repeat the checks without installing anything.

After pulling changes, run `git submodule update --init --recursive` before
building. Run `mac/test.sh 5` for a silent 16-track loopback test.

## Credits

[hdslave](https://github.com/hdslave) created DriftNet and the [SPante](https://github.com/hdslave/SPante)
protocol it receives, and is the maintainer. The sender is part of [DriftOS](https://github.com/hdslave/DriftOS),
which hdslave also built and maintains.

## License

DriftNet is available under [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE).
DriftOS is a separate project with its own license.
