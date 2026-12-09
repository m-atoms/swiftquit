# Swift Quit for macOS

This fork of [Swift Quit](https://github.com/onebadidea/swiftquit) requests a normal quit when an app closes its last window. It incorporates the [macOS 26 polling fix](https://github.com/onebadidea/swiftquit/pull/60) and adds handling for Preview's Open dialog.

Opening Preview directly leaves its file picker available. After a document closes, a remaining picker can count as the last document closing. A new document observed during the delay cancels the quit. Minimized documents count as open. Hiding an app with ⌘H cancels any pending quit. After you unhide it, closing its last window works as usual. Choose **All Apps Except The Following** and add any app you want to keep running.

Open the Xcode project and build the **Swift Quit** scheme, or get the zipped app from a successful [build](https://github.com/m-atoms/swiftquit/actions/workflows/build.yml). The Homebrew cask installs the upstream version. This fork's CI build is ad hoc signed and requires its own Accessibility authorization. Run one version at a time.

See the [security review and test scope](SECURITY-REVIEW.md) before granting access.
