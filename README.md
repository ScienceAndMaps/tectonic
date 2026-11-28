# Global Tectonic Activity

**Explore recent global tectonic events with 3D volcanic terrain sketches.**

[**Open the site →**](https://scienceandmaps.github.io/tectonic/)

![Hand-drawn 3D terrain sketch of Mayon volcano, Philippines, with contour lines and its active summit vent marked in red](og_preview.jpg)

Global Tectonic Activity is an interactive map of the world's volcanoes, set alongside live earthquakes and volcanic
ash clouds. Every volcano can be opened as a 3D terrain sketch: a block diagram drawn in pencil and pen from real elevation
data, in the style of a geology field notebook or textbook illustration.

## What it shows

- **Volcanoes.** The 1,200+ volcanoes of the Smithsonian Institution's Global Volcanism Program, marked by how recently
  each last erupted. The site opens on the most recent eruption in the dataset.
- **Earthquakes.** The US Geological Survey's real-time feed, drawn as quiet ripples sized by magnitude and fading
  with age. Events from the last few hours gently pulse.
- **Volcanic ash.** Aviation ash advisories: drifting ash clouds, with their height and direction, linked to the
  volcano that produced them.
- **Plate boundaries.** The edges of the tectonic plates, where most of this activity happens.

## The 3D sketches

![Animation of Villarrica's 3D sketch: the block is sliced back to the crater to reveal the feeder conduit, then restored](cutaway.gif)

Each sketch is built in the browser from elevation data around the volcano. The block is sized to the volcano itself,
measured from the terrain, so a small island volcano and a vast shield volcano are each framed sensibly.

The terrain is drawn as it might be by hand: a soft graphite wash and hatching for light and shade, inked contour
lines, blue pencil for lakes and red for an active vent. The sides of the block show layered rock, and a cutaway
section slices through the crater to reveal a schematic feeder conduit. The sketch slowly rotates and alternates
between the full block and the cutaway, and can be explored freely: orbit it, change the sun's direction, or
exaggerate the relief. Volcanoes beneath the sea are drawn under a translucent sea surface.

## Data

- Volcanoes: Global Volcanism Program, Smithsonian Institution, *Volcanoes of the World*
- Earthquakes: US Geological Survey, real-time earthquake feeds
- Volcanic ash advisories: international SIGMETs, via the US Aviation Weather Center
- Daily satellite imagery (optional basemap): NASA Global Imagery Browse Services (GIBS)
- Elevation: AWS Terrain Tiles (SRTM and other sources)
- Basemap: Esri World Shaded Relief
- Plate boundaries: Bird (2003), via [fraxen/tectonicplates](https://github.com/fraxen/tectonicplates)

The volcano records are refreshed weekly and the ash advisories about every 30 minutes, by scheduled jobs in this
repository. Earthquakes load live
from the USGS each time the site is opened.

The 3D cutaways are illustrations: the conduit is schematic, not a measured structure.

---

Made by [@ScienceAndMaps](https://github.com/ScienceAndMaps).
