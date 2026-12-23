The GTFS Realtime schema comes from
[MobilityData/gtfs](https://github.com/MobilityData/gtfs/blob/master/gtfs-realtime/proto/gtfs-realtime.proto)
and is distributed under Apache-2.0. The vendored schema has SHA-256
`8feff2c5499e0ff08777e203e49ef702e07be0a8376b8bb2126add311a709299`.

The app builds with checked-in bindings and the decoding files from
[Nanopb 0.4.9.1](https://github.com/nanopb/nanopb/releases/tag/0.4.9.1).
Run this command from the project root to regenerate the bindings after updating
the schema or generator options.

```sh
nanopb_generator -I third_party/gtfs-realtime -D third_party/gtfs-realtime third_party/gtfs-realtime/gtfs-realtime.proto
```
