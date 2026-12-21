# Desktop Shell

Desktop Shell is a keyboard-first shell for Hyprland, built with Quickshell.

## Making changes

- For bugs, reproduce the failure or trace the event sequence that causes it.
  Use the [architecture guide](docs/architecture.md) to locate the component
  that owns the state. Fix it there rather than compensating in each view.
- Keep presentation and interaction in QML, device and session operations in
  the backend, and persistent configuration policy in Nix. Declare runtime
  tools in [nix/package.nix](nix/package.nix).
- Before adding a subscription or timer, check whether a shared model already
  supplies the data. A bar is created per output; keep session-wide work out
  of per-output components.
- Check the [public commands](docs/commands.md) and
  [configuration options](docs/configuration.md) before changing an interface.
  Trace internal callers and remove obsolete code when replacing an
  implementation. Update both sides of any changed contract along with the
  relevant tests and documentation.
- For UI changes, read [DESIGN.md](DESIGN.md) and check which surfaces use
  the affected controls.
- Use synthetic data in fixtures and examples. Keep local machine details,
  private data, and working notes out of the repository.

## Verification

- Enter `nix develop` and run the [focused checks](CONTRIBUTING.md) for the
  affected area. Test backend logic in Rust, QML behavior in Qt Quick Test,
  and process or service interactions with integration fixtures.
- Run `nix flake check` before submission. Run `nix build --quiet` when
  packaging or runtime inputs change.
- Check interaction and rendering changes in Hyprland, preferably in a
  nested or disposable session.
- Before testing a packaged change in a live session, run
  `./result/bin/desktop-shell status --json` from the default package build.
  Check that `matches` is true. Building alone does not update the session.
- For performance changes, measure the same workload before and after.
  Distinguish startup time, interaction latency, and idle resource use.
- Report the checks run and any behavior that remains unverified.
