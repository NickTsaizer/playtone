import Base
import ./artwork.bend as Art
import ./audio.bend as Sink
import ./composition/catalog.bend as CatalogComposition
import ./catalog.bend as Catalog
import ./cover_state.bend as Covers
import ./graphics.bend as Graphics
import ./played_cache.bend as Cache

def encode_cover(directory: String, track: String, url: String, rate: U32, width: U32, height: U32, cols: U32, rows: U32, id: U32, colors: U32, inset: U32) -> IO(Maybe<&2, String>):
  import "./cover_encode.c"

def cover_directory(found: Result<&2, &2, String, String>) -> String:
  match found:
    case Done{path}:
      path
    case Fail{_}:
      ""

def encode(spec: Art.Spec, directory: String, url: String) -> IO(Maybe<&2, String>):
  match spec:
    case Art.Spec{Art.Source{track, _}, id, w, h, c, r, colors, inset}:
      encode_cover(directory, track, url, Sink.rate(), w, h, U32.from_nat(c), U32.from_nat(r), id, colors, inset)

def encode_recovered(url: String, spec: Art.Spec, directory: String) -> IO(Maybe<&2, String>):
  match url:
    case "":
      IO.pure(Maybe<&2, String>, None{})
    case other:
      encode(spec, directory, other)

def recover(data: Maybe<&2, String>, query: String, +spec: Art.Spec, directory: String, family: Catalog.AddressFamily) -> IO(Maybe<&2, String>):
  match data query spec directory:
    case None{} "" _ _:
      IO.pure(Maybe<&2, String>, None{})
    case None{} _ _ "":
      IO.pure(Maybe<&2, String>, None{})
    case None{} words Art.Spec{Art.Source{track, _}, _, _, _, _, _, _, _} path:
      do IO<Maybe<&2, String>>:
        url : String <- CatalogComposition.recover_cover(track, words, family)
        encode_recovered(url, spec, path)
    case found _ _ _:
      IO.pure(Maybe<&2, String>, found)

def load(+spec: Art.Spec, query: String, family: Catalog.AddressFamily, bus: Chan(Maybe<&2, String>)) -> IO(Unit):
  match spec:
    case Art.Spec{Art.Source{_, url}, _, _, _, _, _, _, _}:
      do IO<Unit>:
        found : Result<&2, &2, String, String> <- Cache.directory()
        +directory : String = cover_directory(found)
        saved : Maybe<&2, String> <- encode(spec, directory, url)
        data : Maybe<&2, String> <- recover(saved, query, spec, directory, family)
        Result<&1, &1, Maybe<&2, String>, Unit> <- Chan.send(Maybe<&2, String>, bus, data)
        return Unit{}

def launch(due: Bool, job: Covers.Job, +spec: Art.Spec, query: String, family: Catalog.AddressFamily, bus: Chan(Maybe<&2, String>)) -> IO(Covers.Job):
  match due:
    case True{}:
      do IO<Covers.Job>:
        IO.spawn(Unit, load(spec, query, family, bus))
        return Covers.Loading{spec}
    case False{}:
      IO.pure(Covers.Job, job)

def tick_job(+job: Covers.Job, now: Nat, family: Catalog.AddressFamily, bus: Chan(Maybe<&2, String>)) -> IO(Covers.Job):
  match job:
    case Covers.Waiting{spec, after, query}:
      launch(Nat.is_le(after, now), job, spec, query, family, bus)
    case _:
      IO.pure(Covers.Job, job)

def running(job: Covers.Job) -> Bool:
  match job:
    case Covers.Loading{_}:
      True{}
    case _:
      False{}

def start_detail(+player: Covers.Job, detail: Covers.Job, now: Nat, family: Catalog.AddressFamily, bus: Chan(Maybe<&2, String>)) -> IO(Covers.Job & Covers.Job):
  match player:
    case Covers.Loading{_}:
      IO.pure(Covers.Job & Covers.Job, (detail, player))
    case _:
      do IO<Covers.Job & Covers.Job>:
        next : Covers.Job <- tick_job(detail, now, family, bus)
        return (next, player)

def launch_next(busy: Bool, detail: Covers.Job, player: Covers.Job, +now: Nat, +family: Catalog.AddressFamily, +bus: Chan(Maybe<&2, String>)) -> IO(Covers.Job & Covers.Job):
  match busy:
    case True{}:
      IO.pure(Covers.Job & Covers.Job, (detail, player))
    case False{}:
      do IO<Covers.Job & Covers.Job>:
        next : Covers.Job <- tick_job(player, now, family, bus)
        start_detail(next, detail, now, family, bus)

type Collected is Data:
  Collected{surface: Covers.Surface, result: Maybe<&2, Art.Rendered>}

def received(result: Poll<&1, &1, Maybe<&1, Maybe<&2, String>>, Unit>, +spec: Art.Spec, shown: Maybe<&2, Art.Placed>) -> Collected:
  match result:
    case Ready{Some{Some{pixels}}}:
      Collected{Covers.Surface{Covers.Settled{spec}, shown}, Some{Art.Rendered{spec, pixels}}}
    case Ready{Some{None{}}}:
      Collected{Covers.Surface{Covers.Settled{spec}, shown}, None{}}
    case _:
      Collected{Covers.Surface{Covers.Loading{spec}, shown}, None{}}

def collect(+surface: Covers.Surface, bus: Chan(Maybe<&2, String>)) -> IO(Collected):
  match surface:
    case Covers.Surface{Covers.Loading{spec}, shown}:
      do IO<Collected>:
        result : Poll<&1, &1, Maybe<&1, Maybe<&2, String>>, Unit> <- Chan.try_recv(Maybe<&2, String>, bus, 0)
        return received(result, spec, shown)
    case _:
      IO.pure(Collected, Collected{surface, None{}})

type Planned is Data:
  Planned{job: Covers.Job, overlay: Art.Overlay}

def plan(box: Art.Box, surface: Covers.Surface, result: Maybe<&2, Art.Rendered>, probe: Art.Probe, id: U32, now: Nat) -> Planned:
  match box surface:
    case Art.Box{+place, source, query} Covers.Surface{job, old}:
      +want = Art.request(probe, id, place, source)
      Planned{Covers.stage(job, want, now, query), Art.overlay(old, place, want, result)}

def updated(detail: Art.Overlay, player: Art.Overlay, jobs: Covers.Job & Covers.Job, family: Catalog.AddressFamily, probe: Art.Probe, id: U32, bus: Chan(Maybe<&2, String>)) -> Covers.Update:
  match detail player:
    case Art.Overlay{+right, erase_right, draw_right} Art.Overlay{+left, erase_left, draw_left}:
      (detail_job, player_job) = jobs
      Covers.Update{Covers.State{family, probe, [Covers.Surface{detail_job, right}, Covers.Surface{player_job, left}], id, bus},
        Maybe.is_some(&2, Art.Placed, right), Maybe.is_some(&2, Art.Placed, left), erase_right ++ erase_left, draw_right ++ draw_left}

def show(detail: Planned, player: Planned, +family: Catalog.AddressFamily, probe: Art.Probe, id: U32, now: Nat, +bus: Chan(Maybe<&2, String>)) -> IO(Covers.Update):
  match detail player:
    case Planned{+right, render_right} Planned{+left, render_left}:
      do IO<Covers.Update>:
        jobs : Covers.Job & Covers.Job <- launch_next(running(right) || running(left), right, left, now, family, bus)
        return updated(render_right, render_left, jobs, family, probe, id, bus)

def show_collected(right: Collected, left: Collected, detail: Art.Box, player: Art.Box, family: Catalog.AddressFamily, +probe: Art.Probe, +id: U32, +now: Nat, bus: Chan(Maybe<&2, String>)) -> IO(Covers.Update):
  match right left:
    case Collected{detail_state, detail_result} Collected{player_state, +player_result}:
      show(plan(detail, Covers.refresh_detail(detail_state, player_result), detail_result, probe, id, now),
        plan(player, player_state, player_result, probe, U32.add(id, 1), now), family, probe, id, now, bus)

def surface_at(surfaces: Covers.Surfaces(), index: Nat) -> Covers.Surface:
  Maybe.default(&2, Covers.Surface, List.get(&2, Covers.Surface, surfaces, index), Covers.Surface{Covers.Idle{}, None{}})

def redraw(+surfaces: Covers.Surfaces(), detail: Art.Box, player: Art.Box, family: Catalog.AddressFamily, probe: Art.Probe, id: U32, now: Nat, +bus: Chan(Maybe<&2, String>)) -> IO(Covers.Update):
  do IO<Covers.Update>:
    right : Collected <- collect(surface_at(surfaces, 0n), bus)
    left : Collected <- collect(surface_at(surfaces, 1n), bus)
    show_collected(right, left, detail, player, family, probe, id, now, bus)

def update(state: Covers.State, resized: Bool, detail: Art.Box, player: Art.Box, now: Nat) -> IO(Covers.Update):
  match state resized:
    case Covers.State{family, probe, +surfaces, id, bus} True{}:
      IO.pure(Covers.Update, Covers.Update{Covers.State{family, Art.fresh(probe), Covers.clear_placements(surfaces), id, bus}, False{}, False{}, Covers.erase_placements(surfaces, True{}) ++ Graphics.query_cell(), ""})
    case Covers.State{family, probe, surfaces, id, bus} False{}:
      redraw(surfaces, detail, player, family, probe, id, now, bus)
