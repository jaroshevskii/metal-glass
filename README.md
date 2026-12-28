# glass

A small path tracer in Metal that draws glass on a dark table. No 3D app, no model files: every shape is a few lines of maths in one shader.

![A thick glass ring, orange light from the left, blue light from the right](Images/ring.png)

| Two dates on a timeline | A building at night | The edge of a ring in white light |
|---|---|---|
| ![](Images/dates.jpg) | ![](Images/building.jpg) | ![](Images/split.jpg) |

## Run it

You need a Mac with Apple silicon, macOS 15 and Swift 6.2 or newer. It was tested on an M1 Pro with macOS 27.3 and Swift 6.4.

```sh
swift run -c release glass still ring ring.png
swift run -c release glass still building night.png --at 2.3 --centered
swift run -c release glass frames dates frames --to 5 --fps 30 --width 540 --paths 64
swift run -c release glass movie frames dates.mov --fps 30
```

The last two lines make a small film of five seconds. The whole film has 1020 frames of 1080 x 1920. That takes a while, but you can stop and start again: the finished frames stay. So use a new folder when you change the size or the frame rate.

`brew install open-image-denoise` is optional. If the library is there, it removes the last noise, and 64 paths for each pixel are enough. Without it, use `--paths 1024`.

## How it works

**A path, not a picture.** For every pixel the shader follows a ray from the camera: through the glass, off the table, until it leaves the scene, and it collects the light of the lamps and windows on the way. Where glass meets air, chance decides between reflection and refraction, as often as the Fresnel equations say. One path is noise. The average of many is the picture.

![The same frame with 1, 4, 16, 64 and 256 paths for each pixel](Images/noise.jpg)

**Colours without a filter.** Every path carries one wavelength. The index of refraction is a little higher for blue than for red, so the two leave the glass in different directions. The rainbow on the edges is not painted on. It is about four times stronger than in ordinary optical glass, so that you can see it.

**Shapes without triangles.** An object is a signed distance function: how far is this point from the nearest surface? A ray walks forward by that distance until it is close enough. A ring with round edges is one line.

**Time is an input.** A scene is a function from a time to a camera, lamps and a few numbers. The same time gives the same picture, so a stopped render goes on where it was. Springs come from SwiftUI: `Spring.value(target:time:)`. The paths of a pixel are spread over the time the shutter is open, and that is the motion blur.

## Where things are

| File | What it does |
|---|---|
| [`Trace.metal`](Sources/glass/Shaders/Trace.metal) | Shapes, lamps, the path |
| [`Scenes.swift`](Sources/glass/Scenes.swift) | What you see: objects, cameras, light, movement |
| [`Renderer.swift`](Sources/glass/Renderer.swift) | Runs the shader and adds up the passes |
| [`Denoiser.swift`](Sources/glass/Denoiser.swift) | Loads Open Image Denoise if it is installed |
| [`Picture.swift`](Sources/glass/Picture.swift) | Exposure, PNG and ProRes |
| [`Command.swift`](Sources/glass/Command.swift) | Reads and checks the command line |

## Tests

The best test of a path tracer is a furnace: everything around the glass shines with the same light, and the glass absorbs nothing. If no light is lost or invented, the glass disappears. `swift test` does this for all four objects. It also checks that white light splits into colours, that a cut is never blurred, that more paths give less noise, and that a decade on the timeline is ten times as long as a year.

## What it does not do

- It is not a real-time renderer. A frame of 1080 x 1920 with 64 paths takes one to two seconds on an M1 Pro, depending on the scene.
- Three simple curves turn a wavelength into red, green and blue. That is enough for the eye, not for optics.
- The table shows the glass, but not the lamps themselves. This is a choice: otherwise large white shapes would lie on it.
- Light that the glass focuses on the table is only found by chance, so strong caustics stay noisy.

The timeline comes from [Viso](https://github.com/jaroshevskii/Viso), my app for old family albums, where a date is only as exact as the person who gave it.

The code was written with an AI agent, Claude Code. The distance formulas are the well-known ones by [Inigo Quilez](https://iquilezles.org), the random numbers are PCG by Melissa O'Neill, and the hash comes from [hash-prospector](https://github.com/skeeto/hash-prospector) by Chris Wellons.

## Licence

[MIT](LICENSE)
