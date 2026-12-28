# KeyTrue: your own copy

`site` is the complete app: plain files, no server code, no accounts, no build step.
It needs an https address because iPhones only give the microphone to secure pages.

## Put it online with GitHub Pages (free)

1. Sign in at github.com and create a new **public** repository, for example `keytrue`.
2. Choose "uploading an existing file". Drag in everything **inside** the `site` folder, not the folder itself, and commit.
3. Open Settings, then Pages. Under "Deploy from a branch" pick `main` and `/ (root)`, then Save.
4. After a minute or two the app is at `https://YOURNAME.github.io/keytrue/`.

Any other static web host with https works the same way.

## Put it on the iPhone

1. Open the address in **Safari** and wait for "Ready to use without internet."
2. Tap Share, then Add to Home Screen.
3. Open KeyTrue from the new icon once while online, tap Start listening and allow the microphone.
4. Turn on Airplane Mode and open it again to confirm it works offline.

## Bring your pianos across, and back them up

In the old page: Pianos, open one, Export. In the new Home Screen app: Pianos, Import.
The Home Screen app keeps its own storage, so import there, not in Safari.
Pianos live only on the phone. Export after each tuning; deleting the icon can delete them.

## Moving or changing it later

The address can change: upload `site` anywhere else and repeat the steps.
After editing a file, raise the number in `site/sw.js` so phones pick up the change.
`source` holds the C engine, the script that builds it for the web, and the Xcode project.
