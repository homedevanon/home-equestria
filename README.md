# Home: Equestria · v0.4.0-nightly

An experimental build of the desktop and VR life sim. Get the [Nightly downloads and release notes](https://github.com/homedevanon/home-equestria/releases/tag/nightly) or [install Stable](https://github.com/homedevanon/home-equestria/releases/tag/setup).

## Windows and Linux

Open **Settings → Updates → Builds → Nightly**, then select **Check for updates now**. Run the offered Nightly update and restart the game. Nightly uses a separate save folder.

## Standalone Quest

Sideload the [signed Nightly APK](https://github.com/homedevanon/home-equestria/releases/download/nightly/HomeEquestria-Quest-0.4.0.2612132121-nightly.apk). It installs alongside Stable. Keep the headset online for the first launch while the game downloads 4.2 GB of matching data. Once the title returns, close and reopen Nightly so all bundled mods load at startup.

## Working from source

Use Godot 4.5. This revision is **0.4.0.2612132121-nightly**. Download all five `HomeEquestria-0.4.0.2612132121-nightly-source-data-…zip` files from [Nightly](https://github.com/homedevanon/home-equestria/releases/tag/nightly). Extract each into the project directory beside `project.godot`, merging folders. Then import the project in Godot.

The data archives include the compiled gameplay library. If you edit the bundled modules, run `python3 -IB tools/build/compile_builtins.py` with the game closed before launching it again.

[Report a bug](https://scrumboy.com/1s42pi65) with your build number, hardware and the steps that led to the problem.
