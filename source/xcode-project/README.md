# KeyTrue

A piano tuning app for iPhone and iPad (iOS 16+). All 88 keys, no accounts, no purchases, nothing leaves the device.

## Put it on your phone

1. Open `KeyTrue.xcodeproj` in Xcode 15 or later.
2. Select the KeyTrue target, then Signing & Capabilities. Choose your team and change the bundle identifier from `com.example.keytrue` to your own.
3. Plug in the phone, choose it as the run destination and press Run. The Simulator works for looking around, but judge accuracy on a real phone.

A free Apple ID works; apps signed that way stop opening after 7 days until you run them again from Xcode.

## Tune a piano

1. **Measure.** Mute the outer strings so one string sounds. Play each key once, firmly, and hold it until the phone taps. All 88 is best; every third key gives a usable curve.
2. **Set up.** Choose A4, temperament and stretch style.
3. **Tune.** Turn the pin until the stripes stand still and the number is green (within 1 cent). Tune the other strings of the note to the first by ear.

Use **Nearby** or **Lock** when the app picks the wrong key. Use Lock for any string more than about 50 cents off, because Auto assumes the nearest key.

For a flat piano, measure, turn on Pitch raise in Setup, tune everything once, then turn it off and tune again. Old strings can break: work in small passes and wear eye protection.

## How it works

`Core/tuning_core.c` holds all the maths, in plain C with no dependencies.

- Detection scores every key by how well its stretched partials explain the spectrum.
- Partial frequencies come from the phase change between two overlapping windows.
- Inharmonicity is a least-squares fit of f(n) = nF * sqrt(1 + B n^2).
- The stretch curve is a weighted least-squares fit over the partials that coincide in octaves, twelfths and double octaves.

Pianos are saved as JSON in the app's folder in Files.
