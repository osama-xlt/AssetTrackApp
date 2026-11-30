Setup Android Studio with Flutter
https://docs.flutter.dev/tools/android-studio

To run a Flutter app in Android Studio, install the Flutter and Dart plugins, open your project, select a target device, and click the green Run button.

1. Set Up Plugins & SDK (First-Time Only)

• Install the Flutter plugin. Open Android Studio, go to Settings (or Preferences on macOS) > Plugins, search for Flutter, and click Install. Accept the prompt to install the Dart plugin as well, then restart the IDE.
• Verify your Flutter SDK path. Go to Settings > Languages & Frameworks > Flutter and ensure the Flutter SDK path points to the folder where you extracted the Flutter SDK.

2. Open Your Flutter Project

• Open an existing project. Click Open from the welcome screen (or File > Open), browse to your Flutter project's root folder, and click OK.
• Create a new project. Click New Flutter Project, select Flutter, confirm your SDK path, and follow the prompts to generate the starter app.

3. Choose a Target Device

• Use an Android Emulator. Open the Device Manager icon on the right sidebar (or via Tools > Device Manager). Click the Play button next to an existing virtual device to boot it up, or click Create Virtual Device (+) to set up a new phone profile.
• Use a physical Android phone. Enable Developer Options and USB Debugging on your phone, then plug it into your computer via USB.
• Select the device. Click the device dropdown menu in the top toolbar and pick your running emulator, connected phone, or a web browser (such as Chrome).

4. Build and Run the App

• Launch the app. Make sure main.dart is selected in the run configuration dropdown next to the device selector, then click the green Run (play) icon or press Shift + F10 (Control + R on macOS).
• Use Hot Reload. Once the app launches, save any code edits (Ctrl + S / Cmd + S) or click the Hot Reload (lightning bolt) icon to push UI changes instantly without restarting the app.

Seeding credentials is handled in Java project. It has mock data.