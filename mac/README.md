# DriftNet for Mac

DriftNet receives 16 stereo tracks, three stereo buses and the dry input from
a TORAIZ SP-16 running DriftOS. **No released DriftOS build sends stereo tracks
or the dry input yet.** The 40-channel features in this guide require
the matching app, driver and DriftOS builds. The 0.5.0 package carries all 40
channels. A DriftOS build without **STEREO TRACKS** sends each track in mono;
DriftNet then puts it on both sides of its pair, and the dry input stays
silent. DriftOS 0.0.6-alpha sends only the 16 tracks; turn on the
**DriftOS 0.0.6-alpha** toggle for that build.
DriftNet supports the **DriftNet** and **VBAN / Emberline** network audio options. **DriftNet SP-16** is the
CoreAudio device that DriftNet installs for your DAW. One SP-16 can
feed one Mac in Auto mode.

## Before installing

- Use an **Apple silicon Mac with macOS 14 or newer** for the downloadable
  package. Check **Apple menu → About This Mac**. The package is arm64.
- Use a [DriftOS build with DriftNet Auto](https://github.com/hdslave/DriftOS)
  on the SP-16. Check for **UTILITY → AUDIO → NETWORK AUDIO → CONNECTION**.
  DriftOS 0.0.7 calls this row **SEND 16 TRACKS** and 0.0.6-alpha **DriftNet 16 TRACKS**. If it is absent, the sampler build lacks this feature. Installing
  the Mac package does not change your sampler. Stock SP-16 software
  cannot send these streams. For recovery after long mixer stalls, use
  a build with [this DriftOS sender update](https://github.com/hdslave/DriftOS/commit/ab227e72eabbb120ebecfcf69e00a1b7faa650ac).
- Use one trusted wired LAN with both devices on the same IPv4 subnet.
  A router with DHCP is the simplest starting point. A direct Mac-to-SP-16
  cable also works: leave the Mac's Ethernet service on **Using DHCP** so
  macOS assigns its link-local (169.254.x.x) address when no router answers.
  While the Mac port has that address, DriftNet offers the SP-16 a
  temporary address on the link. Each SP-16 gets its own and keeps it.
  DriftNet stays silent for other devices and on networks with a router. Use a USB Ethernet
  adapter if your Mac needs one. Wi-Fi can add jitter or filter discovery. If the
  Mac is on the same network by both Ethernet and Wi-Fi, turn Wi-Fi off: the
  audio could otherwise arrive over it.
  Audio is unencrypted. Any local peer that completes the handshake can
  request it. Use **OFF** on shared networks.
- Make a short test recording with your SP-16 before a session.

## Install once

1. Download **DriftNet-0.6.5-macOS-arm64.pkg** and **SHA256SUMS.txt**
   from the [DriftNet 0.6.5 release](https://github.com/hdslave/DriftNet/releases/tag/v0.6.5).
   You can also [build the installer](https://github.com/hdslave/DriftNet#build-the-mac-package).
2. For a downloaded package, compare its checksum with the entry in
   **SHA256SUMS.txt**. For example, if your files are in Downloads, run
   the following command with your package filename. Stop if the checksums
   differ.

   ```sh
   cd ~/Downloads
   shasum -a 256 DriftNet-0.6.5-macOS-arm64.pkg
   ```

3. Save your work and quit your DAW and other audio apps. If you are
   upgrading, install over the existing copy. Open the package in Finder, follow
   Installer and approve the shared device with an administrator account.
   Installer asks you to quit DriftNet if it is open. It replaces the app and
   driver, then removes identified DriftNet and legacy copies from the system
   Applications and CoreAudio driver folders. It keeps your settings. Sound
   on the Mac stops for a moment while the new driver loads.
   The installer is **unsigned and unnotarized**. The app and device have
   local ad hoc signatures. macOS blocks an unnotarized package the first time you open it.
   If you trust the source, open **System Settings → Privacy & Security**,
   scroll to the message about DriftNet and click **Open Anyway**. Keep system
   protections enabled. See [Apple’s guidance on downloaded apps](https://support.apple.com/en-us/102445).
4. Open DriftNet and click **Audio driver** at the bottom. It should show
   the same version as DriftNet and **40 channels**. If it doesn't, restart
   the Mac. **Applications → Utilities → Audio MIDI Setup** lists the device as
   **DriftNet SP-16** at 48,000 Hz. Leave your usual speakers or audio
   interface as the Mac output. **When updating from 0.3.8 or earlier, assign
   your DAW inputs again**: those versions put one mono track on each of inputs
   1–16, and DriftNet now puts track 1 on 1–2, track 2 on 3–4 and so on. A DAW that remembers
   devices by ID may need **DriftNet SP-16** selected again once after
   updating to 0.5.1, whose driver has a new ID. Keep only one receiver
   running at a time.

## Preview on speakers or headphones

You can listen without a DAW or the virtual audio device.

1. Connect both devices to the same trusted network. Set **CONNECTION**
   to **AUTO** on the SP-16. If DriftNet is already routing in DAW mode,
   click **Stop**, then choose **Stereo preview**.
2. Check the two-channel output. DriftNet remembers your last preview
   output and otherwise offers the Mac's default stereo output when available.
   Choose your MacBook speakers or headphones. Click **Refresh devices**
   after connecting a new output.
3. Choose a source under **Listen**. Turn the volume
   down. DriftNet selects the SP-16 automatically under **Auto**; click **Start preview**.
   **All tracks** mixes the left sides of the 16 tracks to the left speaker
   and the right sides to the right, at one-quarter level, and gently limits
   loud peaks. A single track plays in stereo at its original level and can
   be louder. Without **STEREO TRACKS** on the sender, tracks play in mono
   on both sides. Choose **Master**, **FX return** or **Phones** to hear a
   stereo bus. These choices require a sender with stereo buses. **Ext Input**
   plays the SP-16's dry input and also needs **STEREO TRACKS**. With the
   **DriftOS 0.0.6-alpha** toggle on, the mix and tracks play in mono.
4. Click **Stop** before changing tracks or outputs. For recording, switch
   to **DAW** and check the device before starting again.
   Preview uses the output's current buffer and leaves the DAW buffer
   selection intact. It does not run alongside DAW routing.

## Record stereo tracks and buses

In **UTILITY → AUDIO → NETWORK AUDIO**, set **STEREO TRACKS** and
**STEREO BUSES** to **AUTO** for automatic selection or **ON** for
**MAC IP** or **MULTICAST**. **AUTO** sends what DriftNet asks for.
With **STEREO TRACKS** off, each pair carries the mono track on both sides
and inputs 39–40 stay silent. With **STEREO BUSES** off, inputs 33–40 stay silent.
**DriftOS 0.0.6-alpha** has neither flow: turn on the
**DriftOS 0.0.6-alpha** toggle in DriftNet to use its two 16-track flows
without waiting for UDP 5008. Each pair then carries the mono track on both
sides. Turn the toggle off for a newer build.

| Direct DAW channels | Type | What to record |
| --- | --- | --- |
| 1–32 | 16 stereo | Track *t* on input 2*t*−1 (left) and 2*t* (right), post-fader |
| 33–34 | Stereo | Master mix, after the DSI master insert by default |
| 35–36 | Stereo | Send FX return after its level control. Silence when inactive. |
| 37–38 | Stereo | Headphone mix with cue and preview, before hardware trim |
| 39–40 | Stereo | Dry input: INPUT L/R as the converter delivers it, before any effect. Not affected by mute. |

Add one stereo track per pair and assign the lower input to the left side.
The driver also publishes channel names to CoreAudio (`Track 1 L`, `Track 1 R`
through `Track 16 L`, `Track 16 R`, then `Master L`/`R`, `FX Return L`/`R`,
`Phones L`/`R` and `Ext Input L`/`R`); applications that read channel names show
them, while some DAWs list channel numbers only.
Check the input numbers again if you use an aggregate. Monitor one mix at
a time. The master can already include the send return. Global mute applies
to inputs 1–38, not to the dry input. The headphone mix may contain private
cue audio.

If macOS still shows the 22-channel driver from 0.3.8, inputs 1–16 carry mono
tracks and 17–22 the buses. DriftNet does not ask for stereo tracks with that
driver. Restart the Mac to load the new one.

With **STEREO TRACKS**, the stream is five flows of 48-frame packets, each with
eight 24-bit channels. The SP-16 sends its engine's own 44.1 kHz samples
unchanged, which saves its processor the conversion. DriftNet converts them once,
to the Mac's 48 kHz. The stream uses about 45 Mbit/s on
the wire, under half of the SP-16 LINK port's 100Base-TX. Keep other heavy
traffic off the same link. Each track flow carries four tracks as their own
left and right channels, L1 R1 to L4 R4. Nothing is mixed or reconstructed.

| Flow | UDP port | Carries |
| --- | --- | --- |
| Tracks 1–4 | 5004 | Left and right of each track |
| Tracks 5–8 | 5006 | Left and right of each track |
| Tracks 9–12 | 5010 | Left and right of each track |
| Tracks 13–16 | 5012 | Left and right of each track |
| Buses and dry input | 5008 | Master, FX return, headphones, dry input |
| Repair packets | 5014 | Replace a lost packet of any of the others |

Without **STEREO TRACKS**, the sender uses the mono layout and nothing
arrives on UDP 5010 or 5012:

| Flow | UDP port | Carries |
| --- | --- | --- |
| Tracks 1–8 | 5004 | Mono, (L+R)/2 |
| Tracks 9–16 | 5006 | Mono, (L+R)/2 |
| Buses | 5008 | Master, FX return, headphones |

**NETWORK MASTER** switches just inputs 33–34. Leave **POST DSI** selected
to record the filter return when the filter is on the master. Use **PRE DSI**
to record the signal going into that insert. Both follow existing XY routing.
This control leaves local playback and the filter assignment unchanged.

## Open Web Display

Use a [DriftOS build with Web Display](https://github.com/hdslave/DriftOS#live-web-display-over-ethernet).
This feature is independent of audio routing. The display and controls travel
over plain HTTP. Use a trusted LAN and keep TCP port 8080 off the internet.
Anyone on that network can open the address while Web Display is on.

1. On the SP-16 open **UTILITY → DISPLAY → WEB DISPLAY** and press the selector
   to turn it on. Wait for **BROWSER ADDRESS**.
2. Click **Web Display** at the bottom of DriftNet. In Auto it checks the
   selected SP-16 or the only discovered sampler. If prompted, choose a unit
   or enter its IPv4 address or full **BROWSER ADDRESS**. Click **Check and open**.
   This also works when using Mac IP or Multicast. Leave audio running if desired.
3. DriftNet checks the display page once and opens it in your default browser.
   The page connects straight away. Click or drag on the screen,
   turn the selector with the scroll wheel or press it with a right-click.
   The sampler's own touch panel takes priority. Only one tab can control it.
   DriftOS 0.0.7 and earlier ask for the eight-digit code shown on the
   sampler first; enter it in the browser. DriftNet opens both pages.
4. Click **Disconnect** in the browser when finished. Turn **WEB DISPLAY** off
   on the sampler to stop serving it. It starts off at each boot.

## Connect and record

1. Plug the SP-16 and Mac into the same router or switch, or directly with
   one cable. On the sampler, leave **CONNECTION** (**SEND 16 TRACKS** in
   DriftOS 0.0.7) on **AUTO**.
   **DESTINATION** should show **DISCOVERABLE** when ready. A unit with no
   usable IP address can take a few extra seconds while it requests one.
   On a direct cable with no router, DriftNet answers the SP-16's DHCP
   request with a temporary 169.254.x.x address while the Mac port holds a
   link-local address.
   After moving the SP-16's cable between a router and the Mac, restart the
   SP-16: it keeps its old address until that lease runs out, up to 10 minutes
   for one from DriftNet and often a day for one from a router.
2. Open **Applications → DriftNet**. Allow local network access if prompted.
   Keep **DAW**, **DriftNet SP-16**, **Adaptive** reserve and **Current**
   device buffer. Under **Auto**, DriftNet selects the only compatible
   SP-16 and starts the stream itself. If several samplers appear, choose
   yours. With a manually chosen output or buffer, press **Start routing**.
   DriftNet identifies the bundled device by its CoreAudio ID. If the ID
   cannot be verified, refresh devices and check the output before starting
   manually. Other DAW interfaces require an explicit start.
   Auto handles the sampler’s reply as soon as it arrives. Discovery and
   control renewals run separately from audio and the user interface.
   Each send sets the deadline for the next renewal.
3. Play a pattern. Look for **Routing**, an increasing **PAIRS** count and
   meter activity on the playing tracks. Each track arrives as its
   post-fader left and right channels. A sender without **STEREO TRACKS**
   sends their average on both channels, and DriftNet shows **Mono tracks**.
   Master effects and send returns are excluded. Global mute affects all
   tracks.
4. In your DAW’s audio settings, set the project or device sample rate to
   **48 kHz**. With separate selectors, choose **DriftNet SP-16** for **input**
   and your speakers or audio interface for **output**. If your DAW has one
   device selector, [set up an Aggregate Device](#one-audio-device-selector).
   Grant the DAW audio input access if prompted. Route the master mix to the
   physical output to keep DAW playback out of the recording.
5. Create 16 stereo audio tracks and assign one DriftNet SP-16 input pair to
   each in order. With DriftNet SP-16 as the direct input, these are inputs
   **1–2** for track 1 through **31–32** for track 16. With an aggregate,
   check the assigned input numbers in Audio MIDI Setup. Enable the stereo
   inputs in the DAW if needed, then arm the tracks and leave DriftNet open.
6. Solo one SP-16 track at a time and check the matching DAW meter. Play
   all 16 for a minute, make a short recording and check it before a take.
   Click **Stop** in DriftNet when finished. If the SP-16 restarts, changes
   address or loses its cable, DriftNet reconnects when the same unit
   announces itself again. After **Stop** it
   stays stopped until you start it or choose another protocol.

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
| No SP-16 appears | Check **AUTO**, both Ethernet links, and **System Settings → Privacy & Security → Local Network → DriftNet** where available. See [Apple’s local network guide](https://support.apple.com/guide/mac-help/mchla4f49138/mac). Allow UDP 52167 for discovery and control, and UDP 5004, 5006, 5008, 5010 and 5012 for audio. Guest networks, separate VLANs and client isolation can block broadcasts. On a direct cable, leave the Mac Ethernet service on **Using DHCP** and keep DriftNet open a few seconds after plugging in; the Mac port must show a 169.254.x.x address so DriftNet can answer the SP-16's DHCP request. |
| Web Display won’t open | Check **WEB DISPLAY** is on and enter the current **BROWSER ADDRESS**. Check TCP 8080 on the trusted LAN. **WAITING FOR ETHERNET** means the sampler needs an IPv4 address. If the setting is absent, update DriftOS. |
| Browser cannot connect | Disconnect the previous tab or close other tabs using Web Display. The page reconnects by itself. If the IP changed, open Web Display again. |
| **WAITING FOR IP** | Check the DHCP server and cable. Auto tries the system address first. On a direct Mac-to-SP-16 cable with no router, leave the Mac Ethernet service on **Using DHCP** and keep DriftNet open: it offers the SP-16 a temporary 169.254.x.x address while the Mac port has a link-local address. On a router network, check that the router's DHCP is working and both devices are on the same subnet. |
| **DriftNet SP-16** missing | Click **Audio driver** in DriftNet and follow its advice, then click **Refresh devices**. Verify the device in Audio MIDI Setup. Use **Silent test** with a stereo device to check network audio without playing it. This test cannot verify a DAW input. |
| The DAW rejects 48 kHz or disables the input | If you’re on a version before **0.3.6**, install the latest DriftNet and restart the Mac to load the updated driver. Set the DAW and monitoring device to **48 kHz**, then reselect **DriftNet SP-16** as input. If you use an aggregate, check its devices in Audio MIDI Setup and reselect it in the DAW. |
| Meters in DriftNet only | Confirm the DAW input, sample rate, permission and record arming. Check the input numbers: track 1 is on 1–2, track 2 on 3–4. Stop **Silent test** or **Stereo preview** and select **DAW** before recording. |
| No Master, FX or Phones meters | Check that DriftOS has **STEREO BUSES** enabled, UDP 5008 is available and your DAW device shows 40 or 22 channels. Use **ON** for manual routes. Check the FX return level and headphone cue selection. On **DriftOS 0.0.6-alpha**, turn on the **DriftOS 0.0.6-alpha** toggle; that build has no bus flow. |
| **Mono tracks** or left and right identical | DriftOS is sending the mono layout. Set **STEREO TRACKS** to **AUTO**, or **ON** for manual routes. A DriftOS build without the setting sends mono tracks; DriftNet puts each on both sides of its pair. A 22-channel driver has no pairs: restart the Mac after installing 0.5.0. |
| No Input meters | The dry input needs **STEREO TRACKS** and **STEREO BUSES**. It travels with the buses on UDP 5008. |
| Some tracks missing | With **STEREO TRACKS**, check UDP 5004 for tracks 1–4, 5006 for 5–8, and 5010 and 5012 for 9–16. Without it, check UDP 5004 for tracks 1–8 and UDP 5006 for tracks 9–16. DriftNet keeps the other tracks playing. When the connection returns, check that the warning clears and all playing tracks show meter activity. |
| Cannot connect or port busy | Quit duplicate receivers and stop any other Mac using this unit. Allow four seconds for an abandoned session to expire. If both track ports stay silent for seven seconds, select the unit again. |
| No way to change the sampler setting | A `driftnet=` launch override locks the DriftOS setting. Remove it from the launch configuration to restore menu control. |
| Gaps or increasing counters | Use wired Ethernet, close unnecessary workloads and increase the reserve. Check the timing section below. |

If only discovery is blocked, choose **Mac IP** in DriftNet. Select the Mac’s
Ethernet interface. In DriftOS choose **OFF**, enter its address in **MAC IP
1–4**, then select **MAC IP**. Alternatively choose **Multicast** on both
ends for 239.16.0.16 and select the wired interface in DriftNet. Click **Start
routing**. Both manual modes need a working IP configuration and transmit
until disabled on the SP-16. Switch the sampler back to **AUTO** or **OFF**
after use.

## VBAN / Emberline

Connect the sampler and Mac by Ethernet. On DriftOS, leave **Utility →
Audio → Network Audio → Connection** on **Auto**. On the Mac, choose
**VBAN / Emberline** under **SP-16 Input**; DriftNet connects the sampler
automatically under **Auto** (if several appear, choose yours). A DriftOS
sender with automatic protocol selection follows the Mac. If the sampler's
**Protocol** setting is editable in Auto, choose the matching protocol there.
To return to native routing, stop on the Mac, choose **DriftNet**; it connects
the sampler again automatically.

For **Emberline**, choose **Mac IP** in DriftNet. Leave **Stream name** blank
and select **All interfaces**. Start **Silent test** or **Stereo preview**,
then choose **DriftNet** in the sender’s **SEND TO** list. While running in
this mode DriftNet answers local VBAN identification requests on UDP **6980**
with its application name. It omits the computer and account names. If the
list is empty, select the wired interface and set the sender destination to
that IP address. **DAW** requires a 40-channel output such as the DriftNet driver.

- **TRACKS** uses the same 40-channel DAW layout as native stereo. Four named
  streams carry the tracks. The master and the six remaining bus channels
  arrive separately. If a stream is lost, the others continue.
- **OUTPUTS** places the eight physical outputs on channels 1–8. **Master**
  mirrors the first pair. Select **Track 1** to hear just that pair.
- For a single VBAN stream enter its exact name, up to 16 UTF-8 bytes. In
  **Mac IP** or **Multicast**, the receiver accepts 1–8 channels of signed
  16-, 24-, 32-bit or float32 PCM at 44.1 or 48 kHz. Mono is duplicated to
  the first pair. Other channels keep their source order. Master mirrors
  the first pair. Samples use DriftNet's 24-bit audio path.

VBAN has no repair packets. Start with **Adaptive** at **10 ms**, matching
the [Emberline Bridge default](https://github.com/spember16/ember16-bridge/blob/28e4fdcb0ee695b6a3ee72ef97ebc3a1c4a1b5fb/Source/Main.cpp#L545-L549).
The lowest fixed VBAN choice in the app is **4 ms**. Use **DriftNet**
for automatic repair with a compatible sender.
**DriftOS 0.0.6-alpha** compatibility applies only to native DriftNet. On
older builds **Connection** was called **Send 16 Tracks** or **DriftNet 16 Tracks**.

## Latency and recovery

**Reserve** controls the Mac receive queue. The app treats each choice as a
minimum and shows the current reserve while routing.

| Protocol | Adaptive start | Fixed minimum choices in ms |
| --- | ---: | --- |
| DriftNet | 8 ms | 2, 4, 5, 6, 8, 10, 12, 20 |
| VBAN / Emberline | 10 ms | 4, 5, 6, 8, 10, 12, 20 |

Use **Adaptive** for recording. Try **2 ms** only on a clean native DriftNet
link. Packets have arrived up to 2.3 ms late even on an idle SP-16.
The app saves your choice and any learned increase separately for each
protocol. On upgrade the old shared choice stays with native DriftNet and
VBAN starts on Adaptive. An unsupported saved choice falls back to Adaptive.

A late packet or less than 1 ms left in the queue can raise the reserve by
1 ms. An interruption can add 2 ms, up to 20 ms. A source pause or a lost
packet alone does not raise it. In DAW mode the app remembers increases and
tries 1 ms less after ten clean minutes. Choosing another value resets
learning for that protocol.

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

If you still hear gaps at 20 ms, the cause is elsewhere. A scheduling stall
longer than the available audio can cause a gap at any setting. In a loopback
test with one group trailing by 2.5 ms and an additional 11 ms sender pause,
only 20 ms stayed free of underruns among 5, 8, 12 and 20 ms.

`~/Library/Logs/DriftNet/DriftNet.log` records each interruption with its time.
If you heard a gap and the log has no line for it, look at the DAW: many reopen
their audio devices when you change an audio input or device setting. FL Studio
did so 47 times in one session, with about 0.1 s of silence each time. Assign
the inputs before you play or record, and use a DAW buffer of 256 samples or more.

**REPAIRED** counts lost packets that DriftNet rebuilt bit for bit. They cost no
audio. A DriftOS build that supports it adds one repair packet to each group of
five on UDP 5014, which covers one lost packet per group.
**GAP FRAMES** and **LATE** are cumulative for the current stream.
After recovery, check whether they keep increasing. Stop and restart to
clear the counters. See the
[measurement guide](https://github.com/hdslave/DriftNet-protocol/blob/main/docs/link.md) for clock and packet diagnostics.

## What gets installed and how to remove it

| Installed item | Purpose |
| --- | --- |
| `/Applications/DriftNet.app` | Native receiver with an embedded helper that runs while connected. |
| `/Library/Audio/Plug-Ins/HAL/DriftNet.driver` | The shared DriftNet SP-16 CoreAudio device. Networking stays in the receiver. |

No third-party audio router or login service is needed. The package runs one
script at the end of an install. It removes earlier DriftNet drivers
under any file name, the app that releases up to 0.3.3 installed under another name, and restarts the Mac's
audio service to load the new driver. It identifies DriftNet's own files by their
bundle identifier and leaves every other driver alone. It does not change the
default device.

To remove the driver:

1. Quit your DAW and other audio apps.
2. In DriftNet, click **Audio driver → Remove driver…**, confirm and enter an
   administrator password in the macOS prompt. The device disappears from the
   device list. **Stereo preview** keeps working without it.
3. To remove DriftNet as well, quit it and move it from Applications to the
   Trash. Remove the driver first: deleting the app alone leaves the driver behind.

To go back to an earlier version, remove the driver and the app this way
first. Releases before 0.5.1 do not know the DriftNet.driver name and would
leave a second device behind, and 0.3.8 and earlier skip files that are newer
than their own.

If DriftNet is already gone, install it again and follow these steps, or use
Finder's **Go → Go to Folder** to move `DriftNet.driver` from
`/Library/Audio/Plug-Ins/HAL` to the Trash and restart the Mac. Remove any
aggregate you created for DriftNet SP-16 in Audio MIDI Setup if you no longer need it.

## Developer checks

- DriftNet and its driver are version 0.6.5. The pinned protocol receiver
  has its own version. The build checks the bundled helper against its
  Cargo metadata.
- The driver publishes per-channel CoreAudio names (`Track 1 L`/`R` through
  `Track 16 L`/`R`, `Master L`/`R`, `FX Return L`/`R`, `Phones L`/`R` and
  `Ext Input L`/`R`) on the device channel elements in both scopes. The driver
  probe checks all 40 names, rejects element 0 and elements past 40.
- Opening Web Display from DriftNet connects the browser page straight away
  with DriftOS builds that no longer ask for the eight-digit code. Older
  DriftOS pages with the code field still work, and older DriftNet builds
  still open the current page.
- On a direct Mac-to-SP-16 cable, DriftNet answers the SP-16's DHCP request
  while the Mac port holds a link-local (169.254.x.x) address, then connects
  the sampler automatically under Auto. The smoke test checks one address per
  SP-16, silence toward other devices and servers, and reconnection after a
  dropout. BusyBox udhcpc, the client the SP-16 uses, took and renewed leases
  from the same code in a container. Versions 0.6.1 to 0.6.5 looked for a
  different client name and never answered it.
- The display check requests only the root page on TCP 8080. It rejects
  redirects and unexpected pages. It never requests frames or sends input.
- `mac/build.sh` builds for the current Mac architecture, tests the actual
  driver bundle in a local host and runs a simulated receive-to-driver path.
  The driver test reselects 48 kHz before and during audio I/O and checks
  that the clock and all 40 channels keep running. The receive-to-driver
  path accepts a 16-, 22- or 40-channel receiver test. It then builds the installer.
- `mac/test.sh 5` checks preview device filtering, explicit start, the mix
  and all 16 single-track, three stereo bus and dry input selections without playing sound. It then tests
  silent CoreAudio playout for 15 seconds with 40
  generated channels (`driftnet-tx -s -B -N`), local discovery on UDP 52167 and media on UDP
  5004/5006/5008/5010/5012/5014. It checks selection, the BUSES, STEREO, NATIVE and REPAIR requests, renewals,
  meter activity, Stop and helper restart. On the development Mac the installed test hook reserves both
  Colima slots, the DriftNet ports and Mac audio for the run. Initial playout still uses CoreAudio. The local
  restart check uses the receiver's clocked output so system audio capture cannot stall a device reopen.
  CI and `--coreaudio-restart` exercise the CoreAudio reopen. Use `--stall-ui` to hold the test UI for 4.5 seconds. Quit
  DriftNet first. Use `mac/test.sh 5 --flow-gap` to suppress
  UDP 5006 (tracks 5–8) for nine seconds and verify their return, or
  `mac/test.sh 5 --stereo-gap` to do the same with UDP 5010 and 5012
  (tracks 9–16).
  Use `mac/test.sh adaptive --older-word` for an SP-16 of an earlier release,
  which DriftNet must answer in its own greeting word.
  Use `mac/test.sh adaptive --loss` to lose one packet every 50 ticks and
  verify that the repair packets replace them.
  Use `mac/test.sh adaptive --bus-gap` to drop only the buses and dry input
  for nine seconds and verify the tracks continue. Use
  `mac/test.sh 5 --bus-source` for a mono-layout sender with buses
  (mono on both sides of each pair, dry input silent) and
  `mac/test.sh 5 --legacy-source` for a 16-channel sender.
  Append `--stereo48` for stereo tracks at 48 kHz, as DriftNet 0.4.0 receives them.
  Combine the two with `mac/test.sh 5 --flow-gap --stall-ui` to check
  renewals and the surviving inputs during the same interruption.
  On GitHub the test uses a 100 ms reserve, because shared virtual machines
  stall. Check timing on a real Mac.
  The test source requests periodic scheduling. Append `--ordinary-source` to exercise a normal
  user-interactive sender. No device buffer setting is changed.
- `mac/package/test.sh` runs the cleanup script on a throwaway folder.
  `mac/package/lifecycle.sh` tests upgrades from 0.3.8, 0.4.0, 0.5.0 and
  0.5.1 with older app and driver copies in place. It records all 40 inputs
  through the installed driver, removes it and installs it again. It changes
  the system it runs on, so it runs only on GitHub's disposable Macs.
- After installation, verify the actual DAW input with a known 16-track
  project, first one track at a time and then together. Confirm that
  muting one strip silences its matching input pair and that a track panned
  hard left reaches only its left input. Check the three
  stereo buses separately with an active send effect, a cue and a master
  filter sweep. Check that a signal on INPUT L/R reaches only inputs 39–40
  and stays there with the tracks muted. Compare Pre DSI and Post DSI on inputs 33–34. Measure one-way
  latency against a recording clock shared by the reference and return.
