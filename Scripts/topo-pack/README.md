# Offline topographic map: size measurements (step 10c, after v1)

The owner moved the offline topographic map to after v1 on 2026-12-21. These two scripts are what the
size round used; they are not the pack builder.

- `measure_topo_pack.py` packs one region the planned way (0.1-degree squares; heights to the metre with a
  median-edge predictor, zigzag, byte planes, LZMA; map lines simplified, quantized and delta-coded, LZMA)
  at 30, 60 and 90 m and reports the sizes. It checks that the height coding decodes back exactly.
- `draw_sample_pictures.py` draws the 10 km picture and a watch-screen crop from those results.

Measured for Colorado (state plus about 5 km, 2,800 squares), 2026-12-21:

| Detail | Heights | Map lines | Pack |
|---|---|---|---|
| 30 m, all roads | 108.5 MB | 30.0 MB | 139 MB |
| 60 m, all roads | 37.4 MB | 30.0 MB | 67 MB |
| 90 m, no town streets | 19.4 MB | 23.2 MB | 43 MB |

A 10 km picture at 5 m a pixel is about 1 MB with contours alone (1600 px: 0.7 MB); the same cut as data
is 30 to 85 KB.

Sources: OpenStreetMap extracts from download.geofabrik.de and USGS 3DEP 1 arc-second tiles from the USGS
National Map. Ask the owner before downloading either. Run with `python3 -I`; it needs numpy, rasterio,
scipy, matplotlib and Pillow, and osmium-tool to make the `.geojsonseq` input:

    osmium tags-filter colorado-latest.osm.pbf w/highway w/waterway=stream,river,canal \
        wr/natural=wood,water wr/landuse=forest,reservoir wr/waterway=riverbank n/natural=peak \
        -O -o filtered.osm.pbf
    osmium export filtered.osm.pbf -f geojsonseq -O -o features.geojsonseq

## The world count (build step 1, 2026-12-28)

Three more scripts choose each 0.1-degree cell's tier (none, small, full) for the whole world:

- `fetch_trail_sources.py` downloads OpenStreetMap from Geofabrik, the files in `world-sources.txt` (84 GB;
  ask the owner first), and keeps trails, hiking routes and park boundaries.
- `count_world_cells.py` counts km of trail, trail inside national parks, hiking routes and park cover per cell.
- `tune_world_tiers.py` adds relief from NOAA's ETOPO1 grid, applies the rule, estimates the world's size
  and draws the tier map. `--search` prints the total for a table of thresholds.

Result on 2026-12-28: full at 50 km of trail and 100 m of relief (or 5 km of trail in a national park), small
at 5 km of trail or a hiking route, gives about 5.0 GB: 2.3 % of land full, 9.5 % small.

The owner then chose 50 km, 1 km and 100 m; Nepal stored as small (`--small-only 26.3,80,30.5,88.3`); a soft
cut in the Alps and the Pyrenees, where only high cells without a town become small (`--high-ground`, `--high-m
1500`, `--towns`, `--town-reach 0`); and neighbouring squares sharing files, at most 32 files a group
(`--group-files 32`): about 6.7 GB of data, 7.0 GB stored in 1,086 groups.

## The file and its builder (build step 2, 2026-12-29)

`measure_topo_pack.py`'s height and line coding became the builder, `Scripts/map-store/build_topo_square.py`: one
1 x 1 degree square (`FWT1`) with a tier per 0.1-degree cell, read from `world-tiers.npy`, and groups of squares that
share stored files (`FWG1`). The format is `Scripts/map-store/FWT1-Format.md`, the reference reader
`read_topo_square.py`, the self-test `topo_selftest.py`.

## The world build

`Scripts/map-store/build_topo_world.py` builds every square of `world-tiers.npy` and lays them into the groups of
`world-groups.json`. `plan` prints what it would download; `build` does it, can be stopped at any time and carries on
where it was. Both readers open every square and every group. Its parts:

- `split_topo_sources.py` sorts one Geofabrik file into squares, so each file is read once and deleted. A park, wood or
  lake across a border is whole in neither country's file; it is put together from both once both are sorted.
- Heights are read straight out of the hosts' files, only the blocks a square's cells lie in.
- `topo_world_selftest.py` checks the park rule, the resampling, the sorting, the borders, and a run that is stopped and
  started again.

Ask the owner before `build` without `--only` or `--squares`: it downloads hundreds of gigabytes.
