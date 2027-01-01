# FWL1: the land file of one map region

What a 5 x 5 degree region of the World map holds beside its rivers and roads (`FWR4`): heights every 15 arc-seconds
(460 m), named peaks and park outlines. The contract between the builder (`build_land_region.py`), the reference reader
(`read_land_region.py`) and the app's reader (`WorldLandRegion`, in `FernletKit/Sources/WorldMapStore/`).
`land_selftest.py` holds the first two together, `WorldLandRegionTests` and `check_maps.swift land` the third with them.
Version 1, 2026-12-29. The app fetches it only where its heights are switched on (`WorldHeightsFeature`; on since 2026-12-30, a field trial).

All integers are little-endian. A *varint* is a LEB128 number of at most five bytes and at most 32 bits. A *zigzag*
stores a signed number n as 2n when n is 0 or more and as -2n - 1 otherwise.

## The file

| Bytes | What |
| --- | --- |
| 0 | `"FWL1"` |
| 4 | version, u8 = 1 |
| 5 | the step of a height, u8 = 10 metres |
| 6 | south, i16: the region's south edge in half degrees, a multiple of 10, -180 to 170 |
| 8 | west, i16: its west edge in half degrees, a multiple of 10, -360 to 350 |
| 10 | the day of the OpenStreetMap data, u16: days since 2020-01-01, or 0 when not recorded |
| 12 | the file's whole length in bytes, u32 |
| 16 | CRC-32 of bytes 0 to 15 followed by bytes 20 to the end, u32 |
| 20 | peaks: how many u32, stored length u32, unpacked length u32. All 0 when there is none |
| 32 | parks: the same three |
| 44 | a kind u8 for each of the 25 tiles: 0 no land, 1 all land, 2 land and water |
| 69 | for each of the 25 tiles: stored length u32, unpacked length u32. Both 0 for kind 0 |
| 269 | the stored pieces end to end: the tiles of kind 1 and 2 in order, then the peaks, then the parks |

South, west and the file's name (`n080w220-10.pack`) are the ones `build_edition.py` uses. Tile t = row x 5 + column is
one square degree; row 0 is the northernmost, column 0 the westernmost. A file has at least one tile with land: a region
without any is not written.

Every stored piece is its own xz stream: `FORMAT_XZ`, `CHECK_NONE`, LZMA2 preset 6 with a 256 KiB dictionary, the
setting of the shore pack, the heights overview and `FWT1`, which Apple's `COMPRESSION_LZMA` decodes (`WorldShoreXZ`).
The stream holds one block and gives its sizes only in its index. Apple's decoder takes a stream cut in its last byte or
with bytes after its end, so the app's reader has to check the stream's header, index and footer itself, as it does for
`FWT1`, and compare what came out with the unpacked length in the head.

## A tile of heights

240 x 240 cells, row by row from the north-west, each 15 arc-seconds: the source's own grid. A cell's height is the
source's at that cell, floor(metres / 10 + 0.5) steps. It stands for the cell's centre. It is a plain height, not the
overview's value that leans toward the top.

A cell is **land**, **inland water** or **sea**, by the shore pack (`Docs/World-Shore-Pack.md`) at the cell's centre: sea
where the coast says so, inland water where the coast says land and the water says water, land otherwise. Land the
source gives no height for, or one under -450 m (sea bed under an ice shelf), is sea here, as in the overview.

Unpacked:

    kind 2 only: 7,200 bytes, a bit per cell, least significant bit first, set for land
                 7,200 bytes, a bit per cell, set for inland water
    base:        varint, the zigzag of the first land cell's height, in steps
    cells:       a varint per cell: the zigzag of its height less its guess

The guess, from the cells already read:

- the first cell: the base
- the rest of the first row: the cell to the west
- the first cell of a later row: the cell to the north
- any other, with W, N and C the cells to the west, north and north-west: the smaller of W and N when C is at least
  both; the larger of W and N when C is at most both; otherwise W + N - C

A cell that is not land has a 0 in the file, so it **holds** its guess. A held number is not a height, and a reader
answers "no height" there. But for inland water it is near the shore's own height, so slopes beside a mountain lake
should be worked out from it; a reader that takes 0 m instead draws a cliff round the lake. For sea use 0 m.

Every number, held ones too, is -45 to 900 steps.

## Peaks

At most 60,000, highest first. Unpacked, per peak:

    height: varint, twice a number, plus 1 when the height is worked out. The number is, for the first peak, its height in
            metres plus 1,000; for each later one, how far it is below the peak before (0 or more). -1,000 to 9,000 m
    east, north: varints
    name, English name, Spanish name

- A **place** in the file is (east, north) in steps of 0.00002 degree from the region's south-west corner, each 0 to
  250,000. A step is 2.2 m north to south.
- A name is a length varint, 0 to 255, and that many bytes of UTF-8. The English and the Spanish name are empty when
  OpenStreetMap has none **or it is the same as the name**. A peak always has a name.
- "Worked out": OpenStreetMap gives no usable height, so this is the highest of the nine cells round the peak. It is
  there to rank the peak by, and is lower than the true top; a reader that shows heights should not show it.

## Parks

At most 40,000, with at most 1,000,000 points in all, largest first. Unpacked, per park:

    kind:  u8. 1 national park, 2 other protected area or nature reserve, 3 other park; plus 4 when this region holds
           the park's label
    area:  varint, in 1,000 m2: for the first park its area, for each later one how much smaller it is than the one before
    label: east, north: varints
    name, English name, Spanish name: as a peak's, but a park's name may be empty
    rings: count varint (1 or more), then per ring: point count varint (3 or more), then per point the zigzags of its
           steps east and north, from the label for a ring's first point, else from the point before

- A place is inside the park when a line from it crosses the rings an odd number of times (even-odd), all rings taken
  together: holes and separate parts need no mark. A ring's last point joins its first.
- A park is cut at the region's edge and runs along it, so the rings are for filling and for "is this place inside". A
  reader that draws the outline leaves out what lies on the edge.
- `area` is the whole park's, past the edge too: "the smallest park here" is the last one in the file that holds the place.
- The label lies inside the rings stored here. A park cut in pieces has one label for the whole of it, in one region
  (the 4); in the other regions the label point is one of that piece's own.

## What a reader refuses

A reader never traps. **On opening**, without unpacking a tile: fewer than 269 bytes; a magic, version or step it does
not know; a corner off the globe or not a multiple of 10; a length that is not the bytes' own or is over 16,000,000; a
wrong CRC-32; a kind over 2 or no tile with land; a piece with one of its numbers 0 and another not; a tile over 187,205
bytes unpacked, or peaks or parks over 8 MiB; more peaks or parks than allowed; lengths that do not fill the file
exactly. A caller that knows which region it asked for compares the corner too.

**On unpacking a piece** (a refused tile does not spoil the others; peaks and parks are small and best read at opening):
an xz stream that fails, ends early, has bytes after its end or is not the length listed; a varint of more than five
bytes or over 32 bits; bytes left over. In a tile: a bit set in both masks, kind 2 with no land or with nothing but
land, a step on a cell that is not land, a number outside -45 to 900. In peaks and parks: a height or an area below its
range; a place outside the region; a name over 255 bytes or not UTF-8, or a peak without one; an unknown kind; a count
the bytes left could not hold; no ring; a ring of fewer than three points; more than 1,000,000 points in all.

## The decoded sha256

`build_land_region.py --check FILE` decodes everything and prints a SHA-256 over what a reader gets, for the app's
reader to match. In order, all little-endian:

    south i16, west i16, day u16
    per tile: its kind u8, then unless it is 0: every cell's number i16, held ones too, then a u8 per cell: 0 sea, 1 land,
        2 inland water
    peaks: count u32, then per peak: height i32 metres, worked out u8 (1 or 0), east u32, north u32, its three names
    parks: count u32, then per park: kind u8 (1 to 3), label here u8 (1 or 0), area u32, east u32, north u32, its three
        names, ring count u32, then per ring: point count u32, then per point: east u32, north u32
    a name: length u16, then its UTF-8 bytes

## Sources

- Heights: NOAA NCEI ETOPO 2022, 15 arc-second, ice surface (CC0-1.0). `build_heights_overview.py` has the address.
- Peaks and parks: OpenStreetMap, under the ODbL.
- Land and water: the shore pack, OpenStreetMap too.
