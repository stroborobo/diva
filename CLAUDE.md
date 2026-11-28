# diva

- Build and install: `make install` (builds, signs, copies to
  `/Applications`, opens); `make test` runs the unit tests (`swift test`);
  `make check` fails when `Sources/DivaCore` imports anything but Foundation;
  `make clean` removes every build product.
- `Sources/DivaCore` is pure (rules, windowing, profile file, wire format)
  and holds everything that has a test; `Sources/Diva` and `Sources/DivaIME`
  are the macOS edge. Logs go to `~/Library/Logs/Diva.log` through `DivaLog`.
- No other toolchain than the system's Xcode; there is no flake.
