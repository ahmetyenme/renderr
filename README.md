# Renderr

A single-file AI render studio for architects and interior designers. Renderr turns a SketchUp / Revit / Rhino screenshot into a photorealistic render **without changing the design**: the camera, geometry, openings and furniture layout are locked in every prompt it writes. It also builds a numbered **material collage (moodboard sheet)** that maps each material in the scene to a reference swatch.

![Renderr app](docs/app.png)

## Why

General image models tend to "improve" an architectural view: they widen rooms, move windows, turn flat cabinet doors into drawers or add furniture. For a designer that makes the render unusable for a client. Renderr wraps the model with strict, structured prompts and a markup workflow so the output stays faithful to the model.

## Features

- **Four modes:** Render, Area (brush mask on the base image), Time of day, Style.
- **Free bridge by default:** Renderr prepares the image and prompt; you paste them into the Gemini or ChatGPT app and drag the result back. An optional paid API mode (Gemini) is off by default; the key stays in your browser.
- **Material list and collage:** pin numbered markers on surfaces, name each material and attach a reference photo. Renderr exports a sheet with a title block like the one below.
- **Touch & fix:** tap a spot on the render, write what should change, and Renderr creates a targeted correction prompt (point, rectangle or lasso area).
- **Projects and archive:** projects, views and renders are stored in IndexedDB; export and import as a single `.renderr.json` file.
- **PDF input:** load a page from an architectural PDF (pdf.js, bundled in `vendor/`).
- **Sheet export:** presentation sheets with a title block ("Drawn by").

![Material collage](docs/material-collage.png)

## Getting started

No build step, server or install. Download the repo and open `Renderr.html` in a modern browser (Chrome or Edge). Try "Örnek sahneyle dene" (try with a sample scene) to see the workflow. The interface is in Turkish; the prompts sent to AI models are in English.

## Tools

- `tools/sketchup/` – a SketchUp extension that exports every scene as a PNG plus a flat-colour **material ID map** and `renderr-export.json`, so material regions can be matched automatically. It leaves the model unchanged.
- `tools/ahk/` – an AutoHotkey v2 experiment for sending the prepared image and prompt to the ChatGPT desktop app on Windows.

## Status

A personal project in active development by an architecture student. Planned next: automatic material matching from the SketchUp ID map, and a PDF → 2D CAD → 3D model pipeline.

## Third-party

- [pdf.js](https://github.com/mozilla/pdf.js) 3.11.174 (Apache-2.0), bundled in `vendor/`.
- Fonts: IBM Plex Mono, Instrument Serif and Inter Tight via Google Fonts (SIL Open Font License).

## License

MIT © Ahmet Yenme
