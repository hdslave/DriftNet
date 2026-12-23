# DriftNet

Record 16 stereo tracks plus the stereo master, send FX return, headphone
mix and dry input from a TORAIZ SP-16 on a Mac over wired Ethernet.
DriftNet finds the sampler and receives audio over the
[DriftNet protocol](https://github.com/hdslave/DriftNet-protocol) or VBAN / Emberline. One installer includes
DriftNet and the **DriftNet SP-16** CoreAudio device for your DAW.

**[Download DriftNet for Mac](https://github.com/hdslave/DriftNet/releases/latest)** · **[Setup and troubleshooting](mac/README.md)** · **[Build from source](#build-the-mac-package)**

**No released DriftOS build sends stereo tracks or the dry input yet.** The
40-channel setup requires the 0.5.0 package and a DriftOS build with
**Stereo Tracks** and **Stereo Buses**. A DriftOS build with stereo buses
alone still works: each track then arrives in mono on both sides of its pair,
and the dry input stays silent.
DriftOS 0.0.6-alpha, the latest release, sends 16 mono tracks; turn on
**DriftOS 0.0.6-alpha** in DriftNet's input panel for that build.

The preview targets Apple silicon and macOS 14 or newer. The installer
is unsigned and unnotarized. The physical SP-16 to DAW path and AES67
interoperability still need verification.

## Listen on Mac speakers or headphones

With both devices on the same trusted network, click **Stop** if DriftNet
is already routing, choose **Stereo preview**, check the two-channel output,
start with low volume and click **Start preview**. **Listen** lets you check the
track mix or one track, or **Master**, **FX return**, **Phones** or
**Ext Input**, the SP-16's dry input. All play in stereo. Click **Stop** before
changing tracks or switching to DAW routing.

## Open the SP-16 display

In DriftOS, turn on **UTILITY → DISPLAY → WEB DISPLAY**. Click **Web Display**
in DriftNet and the browser opens the live screen straight away. You can open
the display while audio is running or on its own. If asked, choose the
sampler or enter its **BROWSER ADDRESS**. DriftOS 0.0.7 and earlier ask for
the eight-digit code shown on the sampler first; enter it in the browser. Use a trusted LAN
because the display and controls use plain HTTP. See the
[display guide](mac/README.md#open-web-display).

## Record in a Mac DAW

1. Quit your audio apps and install DriftNet. The installer removes earlier
   versions and loads the new device. Open **DriftNet** from Applications and
   allow local network access.
2. Connect the SP-16 and Mac to the same trusted LAN, or directly with one
   cable. Wired Ethernet is recommended for both. Use a
   [DriftOS](https://github.com/hdslave/DriftOS) build with DriftNet Auto
   support. **UTILITY → AUDIO → NETWORK AUDIO** defaults to **AUTO**. The
   SP-16 advertises itself without sending audio. On a direct cable with no
   router, leave the Mac's Ethernet service on **Using DHCP** so macOS
   assigns a 169.254.x.x address; DriftNet answers the SP-16's DHCP request
   with a temporary address.
3. In DriftNet, leave **DriftNet** selected under **SP-16 Input**. DriftNet
   finds the SP-16 under **Auto** and connects itself. The app opens
   **DriftNet SP-16** and starts the stream. Check the meters. Use
   **Silent test** to check a stereo device without playing audio. Stop
   before switching modes.
4. Set the DAW to **48 kHz**. Choose **DriftNet SP-16** as the input and your
   speakers or audio interface as the output. If your DAW has one device
   selector, [set up an Aggregate Device](mac/README.md#one-audio-device-selector).
   Add 16 stereo tracks: track 1 on inputs 1–2, track 2 on 3–4 and so on
   to track 16 on 31–32. Arm them and keep DriftNet open while recording.
   Route the master mix to the physical output.

| DAW inputs | What to record |
| --- | --- |
| 1–32 | 16 stereo tracks, track *t* on 2*t*−1 (left) and 2*t* (right) |
| 33–34 | Master mix |
| 35–36 | Post-FX send return |
| 37–38 | Headphone mix |
| 39–40 | Dry input: the SP-16's INPUT L/R before any effect, not affected by mute |

CoreAudio channel names published to DAWs: `Track 1 L`/`R` through `Track 16 L`/`R`, then `Master L`/`R`, `FX Return L`/`R`, `Phones L`/`R` and `Ext Input L`/`R`. Some DAWs show only channel numbers.

Monitor one mix at a time to avoid doubling. In **Utility → Audio → Network Audio**,
leave **Stereo Tracks** and **Stereo Buses** on **Auto** for discovery or
select **On** for manual routes. With **Stereo Tracks** off, each pair carries
the mono track on both sides and inputs 39–40 stay silent. **Network Master** defaults to **Post DSI**.
Select **Pre DSI** to record the signal entering the master filter without
changing local playback.

The SP-16 sends its own 44.1 kHz samples and the Mac converts them to 48 kHz.
The full stream uses about 45 Mbit/s on the wire. The SP-16 LINK port is
100Base-TX, so use a wired network without other heavy traffic.

Updating from 0.3.8 or earlier changes the input numbers: those versions put
one mono track on each of inputs 1–16. Assign your DAW inputs again.

To remove the audio device, click **Audio driver → Remove driver…** in DriftNet.

For a sampler on **DriftOS 0.0.6-alpha**, turn on **DriftOS 0.0.6-alpha** in
DriftNet's input panel. That build sends the two 16-track flows and no stereo
buses. Each pair carries the mono track on both sides and inputs 33–40 stay
silent. Turn it off for a newer DriftOS build.

The receive reserve starts on **Adaptive** at **8 ms** for native DriftNet
and **10 ms** for VBAN / Emberline. Each protocol remembers its own selection
and can grow to 20 ms. Leave the device buffer at **Current**.
Try a 128- or 64-frame device buffer after a clean test with all tracks active.
See [Mac setup and validation](mac/README.md).

Audio is unencrypted. Only use Auto on a trusted network. Choose **OFF**
on the SP-16 to disable discovery and streaming. **Mac IP** and **Multicast**
remain available for networks that block discovery broadcasts.

## Choose a network protocol

With the sampler's network audio on **Auto**, a DriftOS sender with automatic protocol
selection follows the Mac. Choose **DriftNet** or **VBAN / Emberline** under
**SP-16 Input**; if several samplers appear, choose yours. On an earlier VBAN-capable DriftOS
build, set the matching protocol under **Utility → Audio → Network Audio →
Protocol**. Choose **Mac IP** for an Emberline sender or another VBAN app on
UDP 6980. See the [Mac routing guide](mac/README.md#vban--emberline).

Only native **DriftNet** offers a **2 ms** reserve and packet repair with
a compatible sender. The VBAN menu starts at **4 ms**. Use **Adaptive**
for recording. These choices require builds with the new controls.

## Build the Mac package

On macOS 14 or later with Xcode command-line tools, Rust and Python 3,
clone with submodules to fetch the exact protocol revision used by this app.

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
building. Run `mac/test.sh 5` for a silent 40-channel loopback test.

## License

DriftNet is available under [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE).
DriftOS is a separate project with its own license.

Made and maintained by [hdslave](https://github.com/hdslave).
