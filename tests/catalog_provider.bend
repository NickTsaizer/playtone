import Base
import ../src/application/catalog_ports.bend as Ports
import ../src/catalog.bend as Catalog
import ../src/infrastructure/catalog_provider.bend as Provider
import ../src/radio_service.bend as Radio
import ../src/ytmusic.bend as Music

def expect(valid: Bool, cause: String) -> IO(Unit):
  match valid:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, cause)

def browse_result(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{id}, title, _, _, _, _}} <> Nil{}, Some{Catalog.Continuation{"after-browse"}}, "Retried over IPv4.", [], []}:
      expect(String.eq(id, "PLTRACK1234") && String.eq(title, "IPv4 Browse Song"), "Browse lost the IPv4 track.")
    case _:
      IO.die(Unit, 1, "Browse did not retry an empty IPv6 page or lost the continuation.")

def radio_result(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{id}, title, _, _, _, _}} <> Nil{}, None{}, "", Catalog.RadioSource{Music.TrackId{seed}, Some{Catalog.Continuation{"radio-next"}}, "radio-fallback" <> "previous" <> Nil{}} <> Nil{}, Music.TrackId{blocked} <> Nil{}}:
      expect(String.eq(id, "LMNOPQRSTUV") && String.eq(title, "IPv4 Radio Song") && String.eq(seed, "ABCDEFGHIJK") && String.eq(blocked, "ABCDEFGHIJK"), "Radio changed the IPv4 result, seed, or blocked tracks.")
    case _:
      IO.die(Unit, 1, "Radio did not retry an empty IPv6 page or lost continuation state.")

def search_failure(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.SearchFailed{cause}:
      expect(String.eq(cause, "IPv6 returned an empty catalog response.; IPv4 retry failed: YouTube Music search failed (curl exit 22): curl: (22) The requested URL returned error: 403"), "A failed IPv4 retry lost or repeated a cause.")
    case _:
      IO.die(Unit, 1, "Failed IPv4 retry was not reported.")

def main() -> IO(Unit):
  do IO<Unit>:
    browse : Catalog.Search <- Provider.fetch(Ports.Page{Catalog.BrowsePlaylist{Catalog.PlaylistId{"VLPLfallback"}, ""}}, Catalog.Ipv6{})
    browse_result(browse)
    +seed : Music.TrackId = Music.TrackId{"ABCDEFGHIJK"}
    radio : Catalog.Search <- Radio.fetch_radio_continuation(~Provider.fetch, [Catalog.RadioSource{seed, Some{Catalog.Continuation{"radio-fallback"}}, ["previous"]}], [seed], Catalog.Ipv6{})
    radio_result(radio)
    failure : Catalog.Search <- Provider.fetch(Ports.Page{Catalog.SearchSongs{"empty-ipv6-fails"}}, Catalog.Ipv6{})
    search_failure(failure)
    IO.print("Catalog transport passed: Browse and Radio IPv4 retry, continuation, blocked IDs, and explicit failure.")
