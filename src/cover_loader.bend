import Base
import ./artwork.bend as Art
import ./audio.bend as Sink
import ./catalog.bend as Catalog
import ./cover_memory.bend as Memory
import ./cover_state.bend as Covers
import ./graphics.bend as Graphics
import ./played_cache.bend as Cache

def encode_cover(directory: String, track: String, url: String, rate: U32, width: U32, height: U32, cols: U32, rows: U32, id: U32, colors: U32, limit: U32, inset: U32) -> IO(Maybe<&2, Art.Encoded()>):
  import "./cover_encode.c"

def cover_directory(found: Result<&2, &2, String, String>) -> String:
  match found:
    case Done{path}:
      path
    case Fail{_}:
      ""

def encode(spec: Art.Spec, directory: String, url: String) -> IO(Maybe<&2, Art.Encoded()>):
  match spec:
    case Art.Spec{Art.Source{track, _}, id, w, h, c, r, colors, inset}:
      encode_cover(directory, track, url, Sink.rate(), w, h, U32.from_nat(c), U32.from_nat(r), id, colors, Memory.budget(), inset)

def encode_recovered(url: String, spec: Art.Spec, directory: String) -> IO(Maybe<&2, Art.Encoded()>):
  match url:
    case "":
      IO.pure(Maybe<&2, Art.Encoded()>, None{})
    case other:
      encode(spec, directory, other)

def recover(data: Maybe<&2, Art.Encoded()>, query: String, +spec: Art.Spec, directory: String) -> IO(Maybe<&2, Art.Encoded()>):
  match data query spec directory:
    case None{} "" _ _:
      IO.pure(Maybe<&2, Art.Encoded()>, None{})
    case None{} _ _ "":
      IO.pure(Maybe<&2, Art.Encoded()>, None{})
    case None{} words Art.Spec{Art.Source{track, _}, _, _, _, _, _, _, _} path:
      do IO<Maybe<&2, Art.Encoded()>>:
        url : String <- Catalog.recover_cover(track, words)
        encode_recovered(url, spec, path)
    case found _ _ _:
      IO.pure(Maybe<&2, Art.Encoded()>, found)

def load(+spec: Art.Spec, query: String, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Unit):
  match spec:
    case Art.Spec{Art.Source{_, url}, _, _, _, _, _, _, _}:
      do IO<Unit>:
        found : Result<&2, &2, String, String> <- Cache.directory()
        +directory : String = cover_directory(found)
        saved : Maybe<&2, Art.Encoded()> <- encode(spec, directory, url)
        data : Maybe<&2, Art.Encoded()> <- recover(saved, query, spec, directory)
        Result<&1, &1, Maybe<&2, Art.Encoded()>, Unit> <- Chan.send(Maybe<&2, Art.Encoded()>, bus, data)
        return Unit{}

def launch(due: Bool, job: Covers.Job, +spec: Art.Spec, query: String, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Job):
  match due:
    case True{}:
      do IO<Covers.Job>:
        IO.spawn(Unit, load(spec, query, bus))
        return Covers.Loading{spec}
    case False{}:
      IO.pure(Covers.Job, job)

def tick_job(+job: Covers.Job, now: Nat, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Job):
  match job:
    case Covers.Waiting{spec, after, query}:
      launch(Nat.is_le(after, now), job, spec, query, bus)
    case _:
      IO.pure(Covers.Job, job)

def receive(result: Poll<&1, &1, Maybe<&1, Maybe<&2, Art.Encoded()>>, Unit>, +spec: Art.Spec, cache: Art.Cache()) -> Covers.Job & Art.Cache():
  match result:
    case Ready{Some{Some{data}}}:
      (Covers.Settled{spec}, Memory.remember(cache, spec, data))
    case Ready{Some{None{}}}:
      (Covers.Settled{spec}, cache)
    case _:
      (Covers.Loading{spec}, cache)

def collect(+job: Covers.Job, cache: Art.Cache(), bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Job & Art.Cache()):
  match job:
    case Covers.Loading{spec}:
      do IO<Covers.Job & Art.Cache()>:
        result : Poll<&1, &1, Maybe<&1, Maybe<&2, Art.Encoded()>>, Unit> <- Chan.try_recv(Maybe<&2, Art.Encoded()>, bus, 0)
        return receive(result, spec, cache)
    case _:
      IO.pure(Covers.Job & Art.Cache(), (job, cache))

def running(job: Covers.Job) -> Bool:
  match job:
    case Covers.Loading{_}:
      True{}
    case _:
      False{}

def start_detail(+player: Covers.Job, detail: Covers.Job, now: Nat, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Job & Covers.Job):
  match player:
    case Covers.Loading{_}:
      IO.pure(Covers.Job & Covers.Job, (detail, player))
    case _:
      do IO<Covers.Job & Covers.Job>:
        next : Covers.Job <- tick_job(detail, now, bus)
        return (next, player)

def launch_next(busy: Bool, detail: Covers.Job, player: Covers.Job, +now: Nat, +bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Job & Covers.Job):
  match busy:
    case True{}:
      IO.pure(Covers.Job & Covers.Job, (detail, player))
    case False{}:
      do IO<Covers.Job & Covers.Job>:
        next : Covers.Job <- tick_job(player, now, bus)
        start_detail(next, detail, now, bus)

type Planned is Data:
  Planned{job: Covers.Job, overlay: Art.Overlay, cache: Art.Cache()}

def choose(used: +Sigma<Maybe<&2, Art.CachedCover>, _ => Art.Cache()>, job: Covers.Job, +want: Maybe<&2, Art.Spec>, place: Art.Slot, old: Maybe<&2, Art.Placed>, now: Nat, query: String) -> Planned:
  (+hit, memory) = used
  miss = Bool.pick(Maybe<&2, Art.Spec>, Maybe.is_some(&2, Art.CachedCover, hit), None{}, want)
  Planned{Covers.stage(job, miss, now, query), Art.overlay(old, place, want, hit), memory}

def plan(box: Art.Box, surface: Covers.Surface, cache: Art.Cache(), probe: Art.Probe, id: U32, now: Nat) -> Planned:
  match box surface:
    case Art.Box{+place, source, query} Covers.Surface{job, old}:
      +want = Art.request(probe, id, place, source)
      choose(Memory.use(cache, want), job, want, place, old, now, query)

def updated(detail: Art.Overlay, player: Art.Overlay, jobs: Covers.Job & Covers.Job, cache: Art.Cache(), probe: Art.Probe, id: U32, bus: Chan(Maybe<&2, Art.Encoded()>)) -> Covers.Update:
  match detail player:
    case Art.Overlay{+right, erase_right, draw_right} Art.Overlay{+left, erase_left, draw_left}:
      (detail_job, player_job) = jobs
      Covers.Update{Covers.State{probe, [Covers.Surface{detail_job, right}, Covers.Surface{player_job, left}], cache, id, bus},
        Maybe.is_some(&2, Art.Placed, right), Maybe.is_some(&2, Art.Placed, left), erase_right ++ erase_left, draw_right ++ draw_left}

def show(detail: Planned, player: Planned, probe: Art.Probe, id: U32, now: Nat, +bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Update):
  match detail player:
    case Planned{+right, render_right, _} Planned{+left, render_left, memory}:
      do IO<Covers.Update>:
        jobs : Covers.Job & Covers.Job <- launch_next(running(right) || running(left), right, left, now, bus)
        return updated(render_right, render_left, jobs, memory, probe, id, bus)

def plan_player(+detail: Planned, player: Art.Box, surface: Covers.Surface, +probe: Art.Probe, +id: U32, +now: Nat, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Update):
  match detail:
    case Planned{_, _, memory}:
      show(detail, plan(player, surface, memory, probe, U32.add(id, 1), now), probe, id, now, bus)

def surface_at(surfaces: Covers.Surfaces(), index: Nat) -> Covers.Surface:
  Maybe.default(&2, Covers.Surface, List.get(&2, Covers.Surface, surfaces, index), Covers.Surface{Covers.Idle{}, None{}})

def save_progress(progress: Covers.Job & Art.Cache(), shown: Maybe<&2, Art.Placed>) -> Covers.Surface & Art.Cache():
  (job, cache) = progress
  (Covers.Surface{job, shown}, cache)

def collect_surface(surface: Covers.Surface, cache: Art.Cache(), bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Surface & Art.Cache()):
  match surface:
    case Covers.Surface{job, shown}:
      do IO<Covers.Surface & Art.Cache()>:
        progress : Covers.Job & Art.Cache() <- collect(job, cache, bus)
        return save_progress(progress, shown)

def redraw_collected(pair: Covers.Surface & Art.Cache(), right: Covers.Surface, previous: Covers.Surface, detail: Art.Box, player: Art.Box, +probe: Art.Probe, +id: U32, +now: Nat, bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Update):
  (+left, memory) = pair
  plan_player(plan(detail, Covers.refresh_detail(right, previous, left), memory, probe, id, now), player, left, probe, id, now, bus)

def collect_left(pair: Covers.Surface & Art.Cache(), +left: Covers.Surface, detail: Art.Box, player: Art.Box, probe: Art.Probe, id: U32, now: Nat, +bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Update):
  (right, memory) = pair
  do IO<Covers.Update>:
    updated : Covers.Surface & Art.Cache() <- collect_surface(left, memory, bus)
    redraw_collected(updated, right, left, detail, player, probe, id, now, bus)

def redraw(+surfaces: Covers.Surfaces(), cache: Art.Cache(), detail: Art.Box, player: Art.Box, probe: Art.Probe, id: U32, now: Nat, +bus: Chan(Maybe<&2, Art.Encoded()>)) -> IO(Covers.Update):
  do IO<Covers.Update>:
    right : Covers.Surface & Art.Cache() <- collect_surface(surface_at(surfaces, 0n), cache, bus)
    collect_left(right, surface_at(surfaces, 1n), detail, player, probe, id, now, bus)

def update(state: Covers.State, resized: Bool, detail: Art.Box, player: Art.Box, now: Nat) -> IO(Covers.Update):
  match state resized:
    case Covers.State{probe, +surfaces, cache, id, bus} True{}:
      IO.pure(Covers.Update, Covers.Update{Covers.State{Art.fresh(probe), Covers.clear_placements(surfaces), cache, id, bus}, False{}, False{}, Covers.erase_placements(surfaces, True{}) ++ Graphics.query_cell(), ""})
    case Covers.State{probe, surfaces, cache, id, bus} False{}:
      redraw(surfaces, cache, detail, player, probe, id, now, bus)
