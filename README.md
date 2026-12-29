# KeyTrue piano tuner

A piano tuner for all 88 keys that runs in Safari and from an iPhone Home Screen icon. It works without
internet, has no accounts or purchases, and never records or uploads sound.

**Address:** https://anmtan.github.io/KeyTrue/ (the capitals matter)

## Put it on an iPhone

1. Open the address in **Safari** and wait for "Ready to use without internet."
2. Tap … then Share, then **Add to Home Screen**.
3. Open KeyTrue from the new icon, tap **Start listening** and allow the microphone.
4. Turn on Airplane Mode and open it again to check it works offline.

Always use the icon. Safari can erase a site's saved data after seven days of use without a visit,
and the icon keeps its own separate storage.

## Tune a piano

Mute the outer strings with felt or wedges so one string sounds at a time.

1. **Measure.** Play each key firmly and hold it until it says "Measured." All 88 is best; every third key gives a usable curve.
2. **Set up.** In Setup, read the concert pitch suggestion, then choose A4, temperament and stretch style.
3. **Tune.** Needle left is flat, right is sharp. In the green is within 1 cent. The stripes stop when the string is in tune.
4. Unmute the other strings and match them to the first, by ear or with **Unison**.

Use **Nearby** or **Lock** if Auto picks the wrong key, and Lock for strings more than about 50 cents off.
The top keys fade fast and may need a second strike.

## The graphs on the Tune tab

| Graph | What it shows |
|---|---|
| Curve | The target for each key, where it was, and where it is now |
| Pitch | The last 12 seconds of the current key |
| Unison | Each string of a note as its own peak. Line the peaks up on 0. Useful for rough tuning without mutes. Strings closer than about 3 cents merge into one peak, so finish by ear |
| Spectrum | Everything the microphone hears, with the partials numbered |
| Intervals | How far each interval is from beatless, for the tuning you chose |
| Strings | Measured string stiffness |

The small bars above the keyboard show how strong the first ten partials are, each at its own pitch.

## Setup

- **Pitch:** 400 to 480 Hz, with a suggestion for the pitch that moves the strings least.
- **Temperament:** 18 to choose from, or your own. "Purest key" moves an uneven temperament to another key.
- **Stretch:** six styles, or set the weight of fourths, fifths, octaves, twelfths, double octaves, nineteenths and triple octaves.
- **Flat pianos:** set the highest copper-wound string, measure, turn on Pitch raise, tune everything once, turn it off and tune again.
  Old strings can snap: work in small passes and wear eye protection.
- **Dial:** needle, stripes or both.

## History

Shows how close this tuning is, how far the piano has drifted since last time, and a journal for notes.
At the end of a tuning, choose **Start a new tuning visit** in Setup to save it here. Next time, measure a few keys to see the drift.

## Back up your pianos

Pianos live only on the phone. Use **Pianos > Export** after each tuning. Deleting the icon can delete them.

## Update the website

After changing any file, in Terminal:

    cd ~/Documents/Claude/KeyTrue
    bash publish.sh "What changed"

It raises the version number, commits and pushes. The website updates a few minutes later.

## Check the version on your phone

The version is on the start screen and at the bottom of Setup, under **About KeyTrue**. The phone looks for a new
version each time you open the app while online, then updates itself or shows **Update now**. You can also tap
**Check for updates**. Don't delete the icon to force an update, because that can delete your pianos.

## What is here

- `index.html`, `app.js`, `mic.js`, `core.js`, `sw.js`, `manifest.webmanifest` and the icons are the whole app. `publish.sh` uploads changes.
- `source/xcode-project/KeyTrue/Core/` is the tuning engine in C. `source/engine-build/build.sh` turns it into `core.js`
  (needs LLVM's clang with wasm-ld, and python3).
- `source/xcode-project/` is an older native iPhone version. It needs Xcode, has not been compiled, and lacks the newer features.

Tested in Chrome at phone size with recordings of 30 real piano keys. Not yet confirmed on a real iPhone.
