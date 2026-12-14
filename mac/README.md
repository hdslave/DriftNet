# DriftNet for Mac

DriftNet receives 16 mono tracks and three stereo buses from a TORAIZ SP-16
running DriftOS. The 22-channel features in this guide require the matching
app, driver and DriftOS builds. The 0.3.8 package carries all 22 channels.
DriftOS 0.0.6-alpha sends only the 16 tracks; turn on the
**DriftOS 0.0.6-alpha** toggle for that build.
DriftNet uses the **SPante** network audio protocol. **DriftNet SP-16** is the
CoreAudio device that DriftNet installs for your DAW. DriftNet 0.3.6 and
earlier name it **SPante 16** (**Spante 16** through 0.3.3). One SP-16 can
feed one Mac in Auto mode.

## Before installing

- Use an **Apple silicon Mac with macOS 14 or newer** for the downloadable
  package. Check **Apple menu → About This Mac**. The package is arm64.
- Use a [DriftOS build with DriftNet Auto](https://github.com/hdslave/DriftOS)
  on the SP-16. Check for **UTILITY → AUDIO → NETWORK AUDIO → DriftNet 16 TRACKS**.
  Earlier DriftOS builds show **SPante 16 TRACKS** or **SPANTE 16 TRACKS**.
  If the row is absent, the sampler build lacks this feature. Installing
  the Mac package does not change your sampler. Stock SP-16 software
  cannot send these streams. For recovery after long mixer stalls, use
  a build with [this DriftOS sender update](https://github.com/hdslave/DriftOS/commit/ab227e72eabbb120ebecfcf69e00a1b7faa650ac).
- Use one trusted wired LAN with both devices on the same IPv4 subnet.
  A router with DHCP is the simplest starting point. Use a USB Ethernet
  adapter if your Mac needs one. Wi-Fi can add jitter or filter discovery.
  Audio is unencrypted. Any local peer that completes the handshake can
  request it. Use **OFF** on shared networks.
- Make a short test recording with your SP-16 before a session.

## Install once

1. Download **DriftNet-0.3.8-macOS-arm64.pkg** and **SHA256SUMS.txt**
   from the [DriftNet 0.3.8 release](https://github.com/hdslave/DriftNet/releases/tag/v0.3.8).
   You can also [build the installer](https://github.com/hdslave/DriftNet#build-the-mac-package).
2. For a downloaded package, compare its checksum with the entry in
   **SHA256SUMS.txt**. For example, if your files are in Downloads, run
   the following command with your package filename. Stop if the checksums
   differ.

   ```sh
   cd ~/Downloads
   shasum -a 256 DriftNet-0.3.8-macOS-arm64.pkg
   ```

3. Save your work and quit DriftNet and other audio apps. If you are
   upgrading, install over the existing copy. Open the package in Finder, follow
   Installer and approve the shared device with an administrator account.
   The installer is **unsigned and unnotarized**. The app and device have
   local ad hoc signatures. macOS may block installation or loading. Only
   proceed if you trust the source and your Mac permits it. Keep system
   protections enabled. See [Apple’s guidance on downloaded apps](https://support.apple.com/en-us/102445).
4. Restart macOS once. In **Applications → Utilities → Audio MIDI Setup**,
   open the Audio Devices window and check for **DriftNet SP-16** with 22 input
   and 22 output channels at 48,000 Hz. An older driver shows 16 of each
   and still works for tracks 1–16. Leave your usual speakers or audio
   interface as the Mac output. When updating, check the selected DAW
   input and channel assignments before recording. A DAW that remembers
   devices by name may need **DriftNet SP-16** selected again after an
   update from a version that showed **SPante 16**. Keep only one receiver
   running at a time.

## Preview on speakers or headphones

You can listen without a DAW or the virtual audio device.

1. Connect both devices to the same trusted network. Set **DriftNet 16 TRACKS**
   to **AUTO** on the SP-16. In DriftNet, choose **Stereo preview** before
   selecting the sampler.
2. Check the two-channel output. DriftNet remembers your last preview
   output and otherwise offers the Mac's default stereo output when available.
   Choose your MacBook speakers or headphones. Click **Refresh devices**
   after connecting a new output.
3. Choose a source under **Listen**. Turn the volume
   down, select your SP-16 under **Auto** and click **Start preview**. The
   track mix and individual tracks play on both sides. **All tracks** sums the
   tracks at one-quarter level and gently limits loud peaks. A single track
   plays at its original level and can be louder. Choose **Master**,
   **FX return** or **Phones** to hear a stereo pair without summing it
   to mono. These choices require a sender with stereo buses.
4. Click **Stop** before changing tracks or outputs. For recording, switch
   to **DAW** and check the device before starting again.
   Preview uses the output's current buffer and leaves the DAW buffer
   selection intact. It does not run alongside DAW routing.

## Record stereo buses

In **UTILITY → AUDIO → NETWORK AUDIO**, set **STEREO BUSES** to **AUTO**
for automatic selection or **ON** for **MAC IP** or **MULTICAST**.
Use **OFF** for tracks alone. An older sender or 16-channel driver can
still carry inputs 1–16. A 22-channel driver leaves unavailable pairs silent.
**DriftOS 0.0.6-alpha** has no stereo-bus flow: turn on the
**DriftOS 0.0.6-alpha** toggle in DriftNet to use its two 16-track flows
without waiting for UDP 5008. Turn the toggle off for a build with
**Stereo Buses**.

| Direct DAW inputs | Type | What to record |
| --- | --- | --- |
| 1–16 | 16 mono | One post-fader track per input |
| 17–18 | Stereo | Master mix, after the DSI master insert by default |
| 19–20 | Stereo | Send FX return after its level control. Silence when inactive. |
| 21–22 | Stereo | Headphone mix with cue and preview, before hardware trim |

Add one stereo track per pair and assign the lower input to the left side.
Check the input numbers again if you use an aggregate. Monitor one mix at
a time. The master can already include the send return. Global mute applies
to all 22 channels. The headphone mix may contain private cue audio.

**NETWORK MASTER** switches just inputs 17–18. Leave **POST DSI** selected
to record the filter return when the filter is on the master. Use **PRE DSI**
to record the signal going into that insert. Both follow existing XY routing.
This control leaves local playback and the filter assignment unchanged.

## Open Web Display

Use a [DriftOS build with Web Display](https://github.com/hdslave/DriftOS#live-web-display-over-ethernet).
This feature is independent of audio routing. The code, display and controls
travel over plain HTTP. Use a trusted LAN and keep TCP port 8080 off the internet.

1. On the SP-16 open **UTILITY → DISPLAY → WEB DISPLAY** and press the selector
   to turn it on. Wait for **BROWSER ADDRESS** and an eight-digit code.
2. Click **Web Display** at the bottom of DriftNet. In Auto it checks the
   selected SP-16 or the only discovered sampler. If prompted, choose a unit
   or enter its IPv4 address or full **BROWSER ADDRESS**. Click **Check and open**.
   This also works when using Mac IP or Multicast. Leave audio running if desired.
3. DriftNet checks the pairing page once and opens it in your default browser.
   Enter the code there and click **Connect**. Click or drag on the screen,
   turn the selector with the scroll wheel or press it with a right-click.
   The sampler's own touch panel takes priority. Only one tab can control it.
4. Click **Disconnect** in the browser when finished. Turn **WEB DISPLAY** off
   on the sampler to stop serving it. It starts off at each boot and generates
   a new code each time you enable it. DriftNet never saves the code.

## Connect and record

1. Plug the SP-16 and Mac into the same router or switch. On the sampler,
   leave **DriftNet 16 TRACKS** on **AUTO**. **DESTINATION** should show
   **DISCOVERABLE** when ready. A unit with no usable IP address can take
   a few extra seconds while it requests one.
2. Open **Applications → DriftNet**. Allow local network access if prompted.
   Keep **DAW**, **DriftNet SP-16**, **5 ms** reserve and **Current**
   device buffer. Under **Auto**, choose the SP-16. Selecting it starts the
   stream. With a manually chosen output or buffer, press **Start routing**.
   DriftNet identifies the bundled device by its CoreAudio ID. If the ID
   cannot be verified, refresh devices and check the output before starting
   manually. Other DAW interfaces require an explicit start.
   Auto handles the sampler’s reply as soon as it arrives. Discovery and
   control renewals run separately from audio and the user interface.
   Each send sets the deadline for the next renewal.
3. Play a pattern. Look for **Routing**, an increasing **PAIRS** count and
   meter activity on the playing tracks. Each network track is the average
   of its post-fader left and right channels. Master effects and send
   returns are excluded. Global mute affects all tracks.
4. In your DAW’s audio settings, set the project or device sample rate to
   **48 kHz**. With separate selectors, choose **DriftNet SP-16** for **input**
   and your speakers or audio interface for **output**. If your DAW has one
   device selector, [set up an Aggregate Device](#one-audio-device-selector).
   Grant the DAW audio input access if prompted. Route the master mix to the
   physical output to keep DAW playback out of the recording.
5. Create 16 mono audio tracks and assign one DriftNet SP-16 input to each in
   order. With DriftNet SP-16 as the direct input, these are inputs **1–16**.
   With an aggregate, check the assigned input numbers in Audio MIDI Setup.
   Enable the mono inputs in the DAW if needed, then arm the tracks and
   leave DriftNet open.
6. Solo one SP-16 track at a time and check the matching DAW meter. Play
   all 16 for a minute, make a short recording and check it before a take.
   Click **Stop** in DriftNet when finished. After a reboot or address change,
   select the SP-16 again.

### One audio device selector

1. In **Audio MIDI Setup → Audio Devices**, click **+ → Create Aggregate
   Device**. Include **DriftNet SP-16** and the device you listen through.
2. Set both devices to **48 kHz**. Choose a clock source and enable drift
   correction for the unsynchronized device. Check the channel ranges shown
   in the aggregate. They depend on the order of its devices.
3. Select the aggregate in your DAW. Check the mono and stereo
   DriftNet SP-16 input numbers and route the master mix to the physical output
   pair. Keep DriftNet’s output set to **DriftNet SP-16**.

See [Apple’s Aggregate Device instructions](https://support.apple.com/en-us/102171).

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No SP-16 appears | Check **AUTO**, both Ethernet links, and **System Settings → Privacy & Security → Local Network → DriftNet** where available. See [Apple’s local network guide](https://support.apple.com/guide/mac-help/mchla4f49138/mac). Allow UDP 52167 for discovery and control. Guest networks, separate VLANs and client isolation can block broadcasts. |
| Web Display won’t open | Check **WEB DISPLAY** is on and enter the current **BROWSER ADDRESS**. Check TCP 8080 on the trusted LAN. **WAITING FOR ETHERNET** means the sampler needs an IPv4 address. If the setting is absent, update DriftOS. |
| Browser cannot pair | Disconnect the previous tab and use the current eight-digit code. If the IP changed, open Web Display again. |
| **WAITING FOR IP** | Check the DHCP server and cable. Auto tries the system address first. On a unit with the system DHCP client available it can add a temporary wired address. Without a working DHCP path both devices need usable addresses on the same subnet. |
| **DriftNet SP-16** missing | Restart the Mac after installing and click **Refresh devices**. Verify the device in Audio MIDI Setup. Use **Silent test** with a stereo device to check network audio without playing it. This test cannot verify a DAW input. |
| The DAW rejects 48 kHz or disables the input | If you’re on a version before **0.3.6**, install the latest DriftNet and restart the Mac to load the updated driver. Set the DAW and monitoring device to **48 kHz**, then reselect **DriftNet SP-16** as input. If you use an aggregate, check its devices in Audio MIDI Setup and reselect it in the DAW. |
| Meters in DriftNet only | Confirm the DAW input, sample rate, permission and record arming. Check mono input numbering. Stop **Silent test** or **Stereo preview** and select **DAW** before recording. |
| No Master, FX or Phones meters | Check that DriftOS has **STEREO BUSES** enabled, UDP 5008 is available and your DAW device shows 22 channels. Use **ON** for manual routes. Check the FX return level and headphone cue selection. On **DriftOS 0.0.6-alpha**, turn on the **DriftOS 0.0.6-alpha** toggle; that build has no bus flow. |
| Tracks 1–8 or 9–16 missing | Check UDP 5004 for tracks 1–8 and UDP 5006 for tracks 9–16. DriftNet keeps the other eight tracks playing. When the connection returns, check that the warning clears and all playing tracks show meter activity. |
| Cannot connect or port busy | Quit duplicate receivers and stop any other Mac using this unit. Allow four seconds for an abandoned session to expire. If both track ports stay silent for seven seconds, select the unit again. |
| No way to change the sampler setting | A `driftnet=` launch override (`spante=` in earlier DriftOS builds) locks the DriftOS setting. Remove it from the launch configuration to restore menu control. |
| Gaps or increasing counters | Use wired Ethernet, close unnecessary workloads and increase the reserve. Check the timing section below. |

If only discovery is blocked, choose **Mac IP** in DriftNet. Select the Mac’s
Ethernet interface. In DriftOS choose **OFF**, enter its address in **MAC IP
1–4**, then select **MAC IP**. Alternatively choose **Multicast** on both
ends for 239.16.0.16 and select the wired interface in DriftNet. Click **Start
routing**. Both manual modes need a working IP configuration and transmit
until disabled on the SP-16. Switch the sampler back to **AUTO** or **OFF**
after use.

## Latency and recovery

The **Reserve** setting controls the Mac receive queue. **Adaptive** starts
each connection at 4 ms. An underrun or late packet can raise it by 1 ms, up
to 8 ms. The app displays the active reserve while routing. Each increase
allows the queue time to settle, and the reserve stays at its highest
setting until the next connection. Use a fixed reserve when you want a
consistent latency target across sessions.

**Device** can request a CoreAudio buffer size for the selected device. **Current** preserves
the existing size. A specific size can change a shared device and remain in
effect afterwards. The actual frame count appears below the meters. At 48 kHz,
64 frames span 1.33 ms, 128 span 2.67 ms and 512 span 10.67 ms. Total latency
also includes the SP-16 audio period, sender buffering, resampling, Ethernet
and the DAW's monitors and effects.

The app requests a time constraint for its live network worker. The meter
reporter uses a two-slot queue and skips updates under load. The app keeps
reading that queue's output while the UI is busy, retaining the latest
meters and the last activity on each port. The CoreAudio callback never
waits for network data. A shared sample clock aligns every
track. The virtual device matches writes and reads by sample position and
returns silence for an unwritten position. Its storage for past sample
positions does not impose a fixed playback delay.

Try **5 ms** first. Check the counters throughout a busy take. If you
hear gaps, try **8 ms**, then **12 ms**. If those settings still produce
underruns, try **20 ms** to prioritize recording continuity. Each increase
adds monitoring delay. In a loopback test with one group trailing by
2.5 ms and an additional 11 ms sender pause, only 20 ms stayed free of
underruns among these four settings. Your equipment may behave differently.

Try a shorter reserve only after repeatable clean runs. A scheduling
stall longer than the available audio can cause a gap at any setting.
**GAP FRAMES** and **LATE** are cumulative for the current stream.
After recovery, check whether they keep increasing. Stop and restart to
clear the counters. See the
[measurement guide](https://github.com/hdslave/SPante/blob/main/docs/link.md) for clock and packet diagnostics.

## What gets installed and how to remove it

| Installed item | Purpose |
| --- | --- |
| `/Applications/DriftNet.app` | Native receiver with an embedded helper that runs while connected. |
| `/Library/Audio/Plug-Ins/HAL/Spante16.driver` | The shared DriftNet SP-16 CoreAudio device. The file keeps its original name so upgrades replace it. Networking stays in the receiver. |

No third-party audio router or login service is needed. The package has
no installation scripts that restart audio or change the default device.
To uninstall, quit DriftNet and all audio apps. In Finder use **Go → Go to
Folder** to locate the two paths above. Move only those two items to the
Trash, approve the driver removal if prompted, and restart the Mac. Remove
any aggregate you created for DriftNet SP-16 in Audio MIDI Setup if no longer needed.

## Developer checks

- DriftNet and its driver are version 0.3.8. The pinned SPante receiver
  remains at 0.3.4. The build checks it against its own Cargo metadata.
- The display check requests only the root page on TCP 8080. It rejects
  redirects and unexpected pages. It never attempts pairing or requests frames.
- `mac/build.sh` builds for the current Mac architecture, tests the actual
  driver bundle in a local host and runs a simulated receive-to-driver path.
  The driver test reselects 48 kHz before and during audio I/O and checks
  that the clock and all 22 channels keep running. It then builds the installer.
- `mac/test.sh 5` checks preview device filtering, explicit start, the mix
  and all 16 single-track and three stereo bus selections without playing sound. It then tests
  silent CoreAudio playout for 15 seconds with 22
  generated tones, local discovery on UDP 52167 and media on UDP
  5004/5006/5008. It checks selection, renewals, meter activity, Stop and helper
  restart. Use `--stall-ui` to hold the test UI for 4.5 seconds. Quit
  DriftNet first. Use `mac/test.sh 5 --flow-gap` to suppress
  the upper eight tracks for nine seconds and verify their return.
  Use `mac/test.sh adaptive --bus-gap` to drop only the three stereo pairs
  for nine seconds and verify the individual tracks continue. Use
  `mac/test.sh 5 --legacy-source` for a 16-channel sender.
  Combine the two with `mac/test.sh 5 --flow-gap --stall-ui` to check
  renewals and the surviving inputs during the same interruption.
  The test source requests periodic scheduling. Append `--ordinary-source` to exercise a normal
  user-interactive sender. No device buffer setting is changed.
- After installation, verify the actual DAW input with a known 16-track
  project, first one track at a time and then together. Confirm that
  muting one strip silences its matching mono input. Check the three
  stereo pairs separately with an active send effect, a cue and a master
  filter sweep. Compare Pre DSI and Post DSI on inputs 17–18. Measure one-way
  latency against a recording clock shared by the reference and return.
