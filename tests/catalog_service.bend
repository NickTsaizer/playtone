import Base
import ../src/application/catalog_ports.bend as Ports
import ../src/application/catalog_service.bend as Service
import ../src/application/radio_coordinator.bend as Radio
import ../src/catalog.bend as Catalog
import ../src/ytmusic.bend as Music

def track(+id: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, id, "Fixture", None{}, None{}, None{}}

def song(id: String) -> Catalog.Entry:
  Catalog.Song{track(id)}

def fake(request: Ports.Request, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  match request family:
    case Ports.SearchAll{"all"} Catalog.Ipv6{}:
      IO.pure(Catalog.Search, Catalog.RowsOverIpv4{[song("ABCDEFGHIJK")]})
    case Ports.Page{Catalog.BrowseArtist{_}} Catalog.Ipv4{}:
      IO.pure(Catalog.Search, Catalog.SearchFailed{"fixture browse failure"})
    case Ports.Page{Catalog.BrowsePlaylist{Catalog.PlaylistId{"VLPLfake"}, ""}} Catalog.Ipv6{}:
      IO.pure(Catalog.Search, Catalog.PlaylistRows{[song("ABCDEFGHIJK")], Some{Catalog.Continuation{"copy-next"}}, "Retried over IPv4.", [], []})
    case Ports.Page{Catalog.ContinuePlaylist{Catalog.Continuation{"copy-next"}}} Catalog.Ipv4{}:
      IO.pure(Catalog.Search, Catalog.PlaylistRows{[song("LMNOPQRSTUV")], None{}, "", [], []})
    case Ports.Page{Catalog.ContinueRadio{Music.TrackId{id}, Catalog.Continuation{"radio-next"}}} Catalog.Ipv6{}:
      IO.pure(Catalog.Search, Catalog.PlaylistRows{[song(id), song("LMNOPQRSTUV")], Some{Catalog.Continuation{"radio-new"}}, "Retried over IPv4.", [], []})
    case _ _:
      IO.die(Catalog.Search, 1, "Unexpected provider request, continuation, or address family.")

def expect(valid: Bool, cause: String) -> IO(Unit):
  match valid:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, cause)

def claimed(result: Service.State & Maybe<&2, Nat>, expected: Nat) -> IO(Service.State):
  match result:
    case (state, Some{ticket}):
      do IO<Service.State>:
        expect(Nat.is_eq(ticket, expected), "Catalog allocated the wrong generation.")
        return state
    case _:
      IO.die(Service.State, 1, "Catalog did not accept the request.")

def still_pending(result: Service.State & Maybe<&2, Nat>) -> IO(Service.State):
  match result:
    case (state, None{}):
      IO.pure(Service.State, state)
    case _:
      IO.die(Service.State, 1, "Catalog accepted two simultaneous jobs.")

type CatalogPoll is Data:
  CatalogPoll{state: Service.State, reply: Maybe<&2, Service.Reply>}

def catalog_poll(pair: Service.State & Maybe<&2, Service.Reply>) -> CatalogPoll:
  (state, reply) = pair
  CatalogPoll{state, reply}

def awaiting(fuel: Nat, polled: CatalogPoll) -> IO(Service.State & Service.Reply):
  match fuel polled:
    case _ CatalogPoll{state, Some{reply}}:
      IO.pure(Service.State & Service.Reply, (state, reply))
    case 1n+left CatalogPoll{state, None{}}:
      do IO<Service.State & Service.Reply>:
        IO.sleep(5)
        next : Service.State & Maybe<&2, Service.Reply> <- Service.poll(state)
        awaiting(left, catalog_poll(next))
    case _ _:
      IO.die(Service.State & Service.Reply, 1, "Timed out waiting for catalog reply.")

def keep_pending(result: Service.State & Maybe<&2, Service.Reply>) -> IO(Service.State):
  match result:
    case (Service.State{Some{Catalog.Ipv6{}}, Catalog.PendingSearch{1n}, replies}, None{}):
      IO.pure(Service.State, Service.State{Some{Catalog.Ipv6{}}, Catalog.PendingSearch{1n}, replies})
    case _:
      IO.die(Service.State, 1, "Stale reply changed the generation or address family.")

def search_result(result: Service.State & Service.Reply) -> IO(Service.State):
  match result:
    case (Service.State{Some{Catalog.Ipv4{}}, Catalog.IdleSearch{1n}, replies}, Service.CatalogResult{1n, _, Catalog.RowsOverIpv4{Catalog.Song{_} <> Nil{}}}):
      IO.pure(Service.State, Service.State{Some{Catalog.Ipv4{}}, Catalog.IdleSearch{1n}, replies})
    case _:
      IO.die(Service.State, 1, "Search reply did not persist the effective IPv4 family.")

def browse_result(result: Service.State & Service.Reply) -> IO(Unit):
  match result:
    case (state, Service.CatalogResult{2n, Catalog.Ipv4{}, Catalog.SearchFailed{"fixture browse failure"}}):
      Service.close(state)
    case _:
      IO.die(Unit, 1, "Browse failure or generation was lost.")

def closed(result: Poll<&1, &1, Maybe<&1, Service.Reply>, Unit>) -> IO(Unit):
  match result:
    case Ready{None{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Closed catalog state received a late provider reply.")

def late_search(state: Service.State) -> IO(Unit):
  match state:
    case Service.State{_, _, +channel}:
      do IO<Unit>:
        Service.close(state)
        Service.search_job(~fake, 1n, Service.SearchJob{"all"}, Some{Catalog.Ipv6{}}, channel)
        after : Poll<&1, &1, Maybe<&1, Service.Reply>, Unit> <- Chan.try_recv(Service.Reply, channel, 0)
        closed(after)

def search_and_browse() -> IO(Unit):
  do IO<Unit>:
    first : Service.State <- Service.initial(Catalog.Ipv6{})
    submitted : Service.State & Maybe<&2, Nat> <- Service.submit(~fake, Service.SearchJob{"all"}, first)
    pending : Service.State <- claimed(submitted, 1n)
    blocked : Service.State & Maybe<&2, Nat> <- Service.submit(~fake, Service.SearchJob{"all"}, pending)
    bus : Service.State <- still_pending(blocked)
    checked : Service.State <- keep_pending(Service.received(Ready{Some{Service.CatalogResult{0n, Catalog.Ipv4{}, Catalog.Rows{[]}}}}, bus))
    found : Service.State & Service.Reply <- awaiting(200n, CatalogPoll{checked, None{}})
    updated : Service.State <- search_result(found)

    browse : Service.State & Maybe<&2, Nat> <- Service.submit(~fake, Service.BrowseJob{Catalog.BrowseArtist{Catalog.ArtistId{"UCfixture"}}}, updated)
    browsing : Service.State <- claimed(browse, 2n)
    result : Service.State & Service.Reply <- awaiting(200n, CatalogPoll{browsing, None{}})
    browse_result(result)

    session : Service.State <- Service.initial(Catalog.Ipv6{})
    late_search(session)

def copy_reply(result: Service.Reply) -> IO(Unit):
  match result:
    case Service.CopyResult{4n, Catalog.Ipv4{}, "Fixture playlist", Done{Music.Track{Music.TrackId{first}, _, _, _, _, _} <> Music.Track{Music.TrackId{second}, _, _, _, _, _} <> Nil{}}}:
      expect(String.eq(first, "ABCDEFGHIJK") && String.eq(second, "LMNOPQRSTUV"), "Playlist copy lost page order.")
    case _:
      IO.die(Unit, 1, "Playlist copy lost its tracks, title, or effective IPv4 family.")

def radio_reply(result: Service.Reply) -> IO(Unit):
  match result:
    case Service.CatalogResult{5n, _, Catalog.PlaylistRows{_, None{}, _, Catalog.RadioSource{Music.TrackId{seed}, Some{Catalog.Continuation{"radio-new"}}, "radio-next" <> "prior" <> Nil{}} <> Nil{}, Music.TrackId{blocked} <> Nil{}}}:
      expect(String.eq(seed, "ABCDEFGHIJK") && String.eq(blocked, "ABCDEFGHIJK"), "Radio changed the seed or blocked track IDs.")
    case _:
      IO.die(Unit, 1, "Radio continuation lost its sources, tokens, or blocked tracks.")

type RadioPoll is Data:
  RadioPoll{handle: Radio.Handle, update: Radio.Update}

def radio_poll(pair: Radio.Handle & Radio.Update) -> RadioPoll:
  (handle, update) = pair
  RadioPoll{handle, update}

def radio_candidates(fuel: Nat, result: RadioPoll) -> IO(Unit):
  match fuel result:
    case _ RadioPoll{_, Radio.Candidates{Music.Track{Music.TrackId{id}, _, _, _, _, _} <> Nil{}}}:
      expect(String.eq(id, "LMNOPQRSTUV"), "Radio refill returned a blocked track or lost the new candidate.")
    case 1n+left RadioPoll{handle, Radio.NoUpdate{}}:
      do IO<Unit>:
        IO.sleep(5)
        next : Radio.Handle & Radio.Update <- Radio.poll(~fake, handle, 7n)
        radio_candidates(left, radio_poll(next))
    case _ _:
      IO.die(Unit, 1, "Radio did not apply provider refill.")

def start_radio(found: Maybe<&2, Radio.Handle>) -> IO(Unit):
  match found:
    case Some{handle}:
      do IO<Unit>:
        first : Radio.Handle & Radio.Update <- Radio.poll(~fake, handle, 0n)
        radio_candidates(200n, radio_poll(first))
    case None{}:
      IO.die(Unit, 1, "Radio did not start a refill.")

def main() -> IO(Unit):
  do IO<Unit>:
    search_and_browse()
    copy : Service.Reply <- Service.fetch_job(~fake, Service.CopyJob{Catalog.PlaylistId{"VLPLfake"}, "Fixture playlist"}, Catalog.Ipv6{}, 4n)
    copy_reply(copy)
    +seed : Music.TrackId = Music.TrackId{"ABCDEFGHIJK"}
    +sources : List<&2, Catalog.RadioSource> = [Catalog.RadioSource{seed, Some{Catalog.Continuation{"radio-next"}}, ["prior"]}]
    radio : Service.Reply <- Service.fetch_job(~fake, Service.RadioMoreJob{sources, [seed]}, Catalog.Ipv6{}, 5n)
    radio_reply(radio)
    handle : Maybe<&2, Radio.Handle> <- Radio.store_state(Some{Radio.State{sources, [seed], [], Some{Catalog.Ipv6{}}, None{}, False{}, ""}})
    start_radio(handle)
    IO.print("Catalog provider contract passed: typed jobs, generations, closed replies, playlist pages, and Radio refill.")
