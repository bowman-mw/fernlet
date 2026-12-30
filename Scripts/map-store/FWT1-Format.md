# FWT1: a square of the watch's offline topographic map

The contract between the builder (`build_topo_square.py`), the reference reader (`read_topo_square.py`) and the app's
reader (`WorldTopoSquare` and `WorldTopoGroup` in `FernletKit/Sources/WorldMapStore`). `topo_selftest.py` holds the
first two together; `WorldTopoSquareTests.swift`, and `check_maps.swift topo` on real squares, hold the third to them.
Version 1, 2026-12-29. No screen or download uses it yet.

A square is 1 x 1 degree, named by its south-west corner. It holds 100 cells of 0.1 degree, and each cell has its own
tier, so one square can be detailed in a park and plain around it. Squares that lie near each other are stored
together in a group (`FWG1`, below), which is what the map store cuts into files.

All integers are little-endian. A *varint* is a LEB128 number of at most five bytes and at most 32 bits. A *zigzag*
stores a signed number n as 2n when n is 0 or more and as -2n - 1 otherwise.

## Cells, tiers and places

- Cell k = row x 10 + column. Row 0 is the northernmost tenth of the square, column 0 the westernmost. This is the
  order of the world's tier table (`world-tiers.npy`, row 0 at 90 N, column 0 at 180 W).
- Tier 0 is **none**: the cell holds nothing. Tier 1 is **small**: heights every 3 arc-seconds (about 90 m) and no
  town streets. Tier 2 is **full**: heights every arc-second (about 30 m) and every road.
- A place inside a cell is (east, north) in steps of 0.00001 degree from the cell's south-west corner, each 0 to
  10,000. A step is about 1.1 m north to south and 0.85 m east to west at 40 degrees of latitude.
- Everything is cut at the cell's edges, so a cell stands alone: a reader that wants the ground around one spot opens
  only the cells it touches. Where a line crosses an edge, both cells hold the crossing at the same place. A line
  that runs exactly along an edge is in one cell only, the one to its east or north.

## The square

| Bytes | What |
| --- | --- |
| 0 | `"FWT1"` |
| 4 | version, u8 = 1 |
| 5 | where the heights came from, u8: 1 Copernicus GLO-30, 2 USGS 3DEP 1 arc-second, 3 Copernicus GLO-90 |
| 6 | south, i16: the corner's latitude in whole degrees, -90 to 89 |
| 8 | west, i16: the corner's longitude, -180 to 179 |
| 10 | the day of the OpenStreetMap data, u16: days since 2020-01-01, or 0 when not recorded |
| 12 | the square's whole length in bytes, u32 |
| 16 | CRC-32 of bytes 0 to 15 followed by bytes 20 to the end, u32 |
| 20 | tiers: 25 bytes, two bits a cell. Cell k is bits 2(k mod 4) and up of byte 20 + k / 4 |
| 45 | routes: stored length u32, unpacked length u32. Both 0 when the square has no route |
| 53 | the list of cells: for each cell with a tier, in order of k, three u32: its heights' stored length, its map lines' stored length, its map lines' unpacked length |
| then | the routes' stored bytes, then for each cell with a tier, in order of k: its heights, then its map lines |

A cell with a tier always has heights. It may have no map lines: then both of its line lengths are 0. A square with no
cell that has a tier is never written.

Every stored piece (the routes, a cell's heights, a cell's map lines) is its own xz stream: `FORMAT_XZ`, `CHECK_NONE`,
LZMA2 preset 6 with a 256 KiB dictionary. That is the shore pack's and the heights overview's setting, which Apple's
`COMPRESSION_LZMA` decodes (`WorldShoreXZ`). The stream holds one block and gives its sizes only in its index, as
Python's `lzma.compress` writes it. Apple's decoder takes a stream cut in its last bytes or with bytes after its end, so
the app's reader checks the stream's header, index and footer itself.

## Heights

A cell's heights are a grid of 360 x 360 (full) or 120 x 120 (small) whole metres above sea level, row by row from the
north-west.

- Full: sample (i, j) is the ground at the cell's north edge less i arc-seconds, its west edge plus j arc-seconds. The
  cell's south and east edges are not in it; they are the first row and column of the cells beyond.
- Small: sample (i, j) is the mean of the nine full samples (3i to 3i + 2, 3j to 3j + 2), so it sits at their middle.
- Rounded half up. A sample the source lacks holds the mean of the cell's other samples, or 0 when it lacks them all.
- Sea level is the source's own: EGM2008 for Copernicus, NAVD 88 for the USGS.

Unpacked, the xz stream is 2 x side x side bytes: first the low byte of every sample's number, then the high byte of
every sample's number, each row by row. A sample's number is the zigzag of its height less its guess. The guess is the
median-edge guess of LOCO-I from heights already read:

- the first sample: 0
- the rest of the first row: the sample to the west
- the first sample of a later row: the sample to the north
- any other, with W, N and C the samples to the west, north and north-west: the smaller of W and N when C is at least
  both; the larger of W and N when C is at most both; otherwise W + N - C.

A height is -1,000 to 9,000.

## Map lines

Unpacked, a cell's map lines are:

    names:    count varint, then per name: its length varint (1 to 255), its UTF-8 bytes
    sections: until the bytes end, per section: kind u8, count varint (1 or more), then that many features

Sections come in rising order of kind, each kind at most once.

| Kind | What | A feature's shape |
| --- | --- | --- |
| 1 | Trail: path, bridleway, steps, via ferrata | way |
| 2 | Track: a farm or forest road | way |
| 3 | Footway or cycleway | way |
| 4 | Main road: motorway, trunk, primary, secondary | way |
| 5 | Minor road: tertiary, unclassified | way |
| 6 | Town street: residential, service, living street, pedestrian; sidewalks and crossings | way |
| 7 | Stream | line |
| 8 | River or canal | line |
| 9 | The edge of a national park | line |
| 10 | The edge of another protected area or nature reserve | line |
| 11 | Woods | area |
| 12 | Water: lake, reservoir, wide river | area |
| 13 | Peak | peak |

    way:    name, marks, points
    line:   name, points
    area:   name, ring count varint (1 or more), then per ring: points (3 or more)
    peak:   name, height varint, east varint, north varint

    name:   varint. 0 is no name, n is the cell's name n, counted from 1
    marks:  count varint, then per mark a varint. The hiking routes the way carries, as numbers in the square's list of
            routes (below), rising: the first varint is the first number, each later one is the step from the number
            before, less 1
    points: count varint (2 or more for a way or a line), east varint, north varint of the first point, then for each
            later point: zigzag of its east less the point before's, zigzag of its north less the point before's
    height: 0 is not known, h is h - 1,001 metres (so 1 is -1,000 m and 10,001 is 9,000 m)

- An area's first ring is its outline and the rest are holes. A ring's last point joins its first. An area cut at a
  cell's edge runs along that edge, so areas are for filling; a reader that outlines one leaves out what lies on the
  edge.
- A park is its edge only, as lines. It is not cut into an area, so no line runs along a cell's edge.
- A peak's height is OpenStreetMap's. The builder never works one out; a reader may read the cell's own heights.
- What the builder names: trails, tracks, footways, park edges and peaks. The format lets any feature carry a name.
- In a small cell the builder drops town streets, except one a hiking route follows.

## Routes

A hiking route is OpenStreetMap's `route=hiking` or `route=foot` relation. It is not stored as a second line: the ways
it follows carry its number. Unpacked, the square's routes are:

    count varint, then per route: name (length varint 0 to 255, UTF-8), ref (the same), network u8, colour u8

- network: 0 not given, 1 local, 2 regional, 3 national, 4 international.
- colour, from the route's waymark: 0 not given, 1 red, 2 blue, 3 green, 4 yellow, 5 orange, 6 black, 7 white,
  8 brown, 9 purple.
- Only routes that a way stored in this square carries are listed. Numbers count from 0 and mean nothing in another
  square.

## What a reader refuses

A reader never traps. It refuses, in this order of cost:

**On opening a square**, without unpacking anything: fewer than 53 bytes; a magic, version or heights source it does
not know; a corner off the globe; a length that is not the bytes' own or is over 16,000,000; a wrong CRC-32; a tier of
3; no cell with a tier; routes with one length 0 and the other not, or over 1 MiB unpacked; a cell with no heights,
with one line length 0 and the other not, or with over 4 MiB of map lines unpacked; lengths that do not fill the
square exactly.

**On unpacking a cell** (a refused cell does not spoil the others): an xz stream that fails, ends early, has bytes
after its end, or is not exactly the length expected (2 x side x side for heights; the listed length for map lines and
routes); a height outside -1,000 to 9,000; a varint of more than five bytes or over 32 bits; any count that the bytes
left could not hold; a name of 0 or over 255 bytes or not UTF-8; a kind of 0 or over 13, out of order or twice; a
section of no features; a name or route number that is not in its list; a point outside 0 to 10,000; a way or line of
fewer than two points, a ring of fewer than three, an area of no rings; a peak's height over 10,001; a route's network
over 4 or colour over 9; bytes left over after the routes.

`topo_selftest.py` checks each of these by name, then damages squares at random, nine thousand times, and requires
that the reference reader raises nothing but its refusal.

## FWG1: a group of squares

Most squares are far smaller than a stored file (500,000 bytes), and a square stored alone would be padded up to whole
files. So neighbouring squares share files: a group is a block of 1, 2, 4, 8, 16 or 32 degrees on a side, its squares
laid end to end behind a list that says where each one starts.

| Bytes | What |
| --- | --- |
| 0 | `"FWG1"` |
| 4 | version, u8 = 1 |
| 5 | side in degrees, u8: 1, 2, 4, 8, 16 or 32 |
| 6 | south, i16, and at 8 west, i16: the group's south-west corner in whole degrees |
| 10 | count of squares, u16: 1 to side x side |
| 12 | the group's whole length in bytes, u32: at most 16,000,000 |
| 16 | CRC-32 of bytes 0 to 15 followed by the list, u32 |
| 20 | the list: per square south i16, west i16, offset u32, length u32. 12 bytes each |
| then | the squares, each a whole `FWT1` |

- The list is sorted by south, then by west. Offsets count from the group's first byte. The first square starts right
  after the list, each next one where the one before ends, and the last ends at the group's length.
- A reader refuses: a magic, version or side it does not know; a length that is not the bytes' own or is over
  16,000,000; a count of 0 or over side x side; a wrong CRC-32; a square outside the group's block, out of order or
  listed twice; an offset that leaves a gap or an overlap; a listed length under 53; and a square whose own corner is
  not the one the list gives.
- **Which groups.** The world count's rule (`plan_groups` in the builder, `groups()` in
  `Scripts/topo-pack/tune_world_tiers.py`): start from blocks of 32 degrees counted from 90 N, 180 W; halve any block
  whose group would be over 32 files, down to one square. Groups are therefore of uneven size, small in the Alps and
  huge over Siberia. The last column of blocks starts at 172 E and its box runs past 180; its squares do not.
- **Stored files.** The map store cuts a group into files of 500,000 bytes (`build_edition.py`: each encrypted
  with its own key, padded with zeros, under a meaningless name). Only a group's last file is padded. Byte b of a
  group is in file b / 500,000, so a square at `offset` of `length` bytes is in files offset / 500,000 to
  (offset + length - 1) / 500,000, and a phone that wants one square fetches those files and no others. The builder
  writes a group as `<n|s>LLL<e|w>LLL-SS.pack`, the name `build_edition.py` reads (corner and side in half degrees,
  layer `topo`; layer `trails` was meant for this once and stays unused).
- **The edition.** Groups have an edition file of their own, with its own key (`build_edition.py --topo`; the layout is
  in its docstring, the app's reader is `MapStoreTopoEdition`). It carries every group's list with a checksum for each
  square, so a phone chooses files, and proves a square genuine, without the group's first file or its other squares.
  A group listed there is a block of the grid above, and only its box may run past 180.

## Sources

- Map lines, names, routes, parks and peaks: OpenStreetMap, under the ODbL. The builder's docstring has the osmium
  commands.
- Heights: USGS 3DEP 1 arc-second where it has the whole square, else Copernicus DEM GLO-30. Both put a sample on every
  whole arc-second, so below 50 degrees of latitude a cell's grid is the source's own samples.
- Above 50 degrees Copernicus spaces its columns wider: 1.5 arc-seconds, then 2 from 60 degrees and 3 from 70 (and the
  rows stay at one). The builder puts the grid's samples on the straight line between the two columns beside them. The
  format does not say so, and a reader need not know: a square is always on the arc-second grid. Tried on 1 arc-second
  tiles thinned to those spacings, a full cell is off by 0.4 to 2 m on average, and is stored in 0.7 to 0.85 of the bytes.
- The squares GLO-30 leaves out (Armenia, Azerbaijan) come from Copernicus GLO-90, whose samples are 3 arc-seconds
  apart. The world build stores their full cells as small: there is no finer detail to store.
- Protected areas: a park, reserve, forest or wilderness is kept. Land that is protected only as a landowner's, a
  utility's or a tribe's holding is not, nor is an area without a name: `not_a_park()` in the builder.
