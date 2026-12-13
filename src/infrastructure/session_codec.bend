import Base
import ../catalog.bend as Catalog
import ../history.bend as History
import ../json.bend as Json
import ../library.bend as Library
import ../ytmusic.bend as Music

def array(fields: List<&2, String>) -> String:
  "[" ++ String.join(fields, ",") ++ "]"

def encode_items(~A: Data, ~encode: A -> String, items: List<&2, A>) -> List<&2, String>:
  match items:
    case Nil{}:
      []
    case item <> rest:
      encode(item) <> encode_items(~A, ~encode, rest)

def decode_items(~A: Data, ~decode: Json.Value -> Maybe<&2, A>, items: List<&2, Json.Value>) -> Maybe<&2, List<&2, A>>:
  match items:
    case Nil{}:
      Some{[]}
    case first <> rest:
      do Maybe<&2, List<&2, A>>:
        item : A <- decode(first)
        tail : List<&2, A> <- decode_items(~A, ~decode, rest)
        return item <> tail

def encode_text(value: Maybe<&2, String>) -> String:
  match value:
    case Some{text}:
      Json.quote_exact(text)
    case None{}:
      "null"

def decode_text(value: Json.Value) -> Maybe<&2, String>:
  match value:
    case Json.JsonText{text}:
      Some{text}
    case _:
      None{}

def encode_duration(value: Maybe<&2, U32>) -> String:
  match value:
    case Some{seconds}:
      U32.show(seconds)
    case None{}:
      "null"

def decode_duration(value: Json.Value) -> Maybe<&2, U32>:
  match value:
    case Json.Number{number}:
      number
    case _:
      None{}

def track_value(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, title, artist, cover, album, duration}:
      array([Json.quote_exact(id), Json.quote_exact(title), Json.quote_exact(artist), encode_text(cover), encode_text(album), encode_duration(duration)])

def track_from(value: Json.Value) -> Maybe<&2, Music.Track>:
  match value:
    case Json.Array{[Json.JsonText{id}, Json.JsonText{title}, Json.JsonText{artist}, cover, album, duration]}:
      Some{Music.Track{Music.TrackId{id}, title, artist, decode_text(cover), decode_text(album), decode_duration(duration)}}
    case _:
      None{}

def track_row(track: Music.Track) -> String:
  track_value(track) ++ "\n"

def encode_tracks(tracks: List<&2, Music.Track>) -> String:
  String.join(encode_items(~Music.Track, ~track_row, tracks), "")

def decode_track(text: String) -> Maybe<&2, Music.Track>:
  do Maybe<&2, Music.Track>:
    value : Json.Value <- Json.parse(text)
    track_from(value)

def entry_value(entry: Catalog.Entry) -> String:
  match entry:
    case Catalog.Song{track}:
      array(["0", track_value(track)])
    case Catalog.Artist{Catalog.ArtistId{id}, title, desc, cover}:
      array(["1", Json.quote_exact(id), Json.quote_exact(title), Json.quote_exact(desc), encode_text(cover)])
    case Catalog.Playlist{Catalog.PlaylistId{id}, title, desc, cover}:
      array(["2", Json.quote_exact(id), Json.quote_exact(title), Json.quote_exact(desc), encode_text(cover)])

def entry_from(value: Json.Value) -> Maybe<&2, Catalog.Entry>:
  match value:
    case Json.Array{[Json.Number{Some{0}}, track]}:
      do Maybe<&2, Catalog.Entry>:
        row : Music.Track <- track_from(track)
        return Catalog.Song{row}
    case Json.Array{[Json.Number{Some{1}}, Json.JsonText{id}, Json.JsonText{title}, Json.JsonText{desc}, cover]}:
      Some{Catalog.Artist{Catalog.ArtistId{id}, title, desc, decode_text(cover)}}
    case Json.Array{[Json.Number{Some{2}}, Json.JsonText{id}, Json.JsonText{title}, Json.JsonText{desc}, cover]}:
      Some{Catalog.Playlist{Catalog.PlaylistId{id}, title, desc, decode_text(cover)}}
    case _:
      None{}

def track_id_value(id: Music.TrackId) -> String:
  match id:
    case Music.TrackId{text}:
      Json.quote_exact(text)

def track_id_from(value: Json.Value) -> Maybe<&2, Music.TrackId>:
  match value:
    case Json.JsonText{text}:
      Some{Music.TrackId{text}}
    case _:
      None{}

def continuation_value(value: Maybe<&2, Catalog.Continuation>) -> String:
  match value:
    case Some{Catalog.Continuation{token}}:
      Json.quote_exact(token)
    case None{}:
      "null"

def continuation_from(value: Json.Value) -> Maybe<&2, Catalog.Continuation>:
  match value:
    case Json.JsonText{text}:
      Some{Catalog.Continuation{text}}
    case _:
      None{}

def radio_value(source: Catalog.RadioSource) -> String:
  match source:
    case Catalog.RadioSource{id, next, seen}:
      array([track_id_value(id), continuation_value(next), array(encode_items(~String, ~Json.quote_exact, seen))])

def radio_from(value: Json.Value) -> Maybe<&2, Catalog.RadioSource>:
  match value:
    case Json.Array{[Json.JsonText{id}, next, Json.Array{seen}]}:
      do Maybe<&2, Catalog.RadioSource>:
        tokens : List<&2, String> <- decode_items(~String, ~decode_text, seen)
        return Catalog.RadioSource{Music.TrackId{id}, continuation_from(next), tokens}
    case _:
      None{}

def paging_fields(token: Catalog.Continuation, seen: List<&2, String>, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>) -> List<&2, String>:
  [continuation_value(Some{token}), array(encode_items(~String, ~Json.quote_exact, seen)), array(encode_items(~Catalog.RadioSource, ~radio_value, sources)),
    array(encode_items(~Music.TrackId, ~track_id_value, blocked)), array(encode_items(~Music.TrackId, ~track_id_value, radio_seen))]

def nat_value(value: Nat) -> String:
  Json.quote(Nat.show(value))

def paging_value(paging: History.Paging) -> String:
  match paging:
    case History.Exhausted{}:
      array(["0"])
    case History.More{token, seen, fill, sources, blocked, radio_seen}:
      array("1" <> Bool.pick(String, fill, "1", "0") <> paging_fields(token, seen, sources, blocked, radio_seen))
    case History.Fetching{token, seen, ticket, sources, blocked, radio_seen}:
      array("2" <> nat_value(ticket) <> paging_fields(token, seen, sources, blocked, radio_seen))
    case History.PageFailed{token, seen, cause, sources, blocked, radio_seen}:
      array("3" <> Json.quote_exact(cause) <> paging_fields(token, seen, sources, blocked, radio_seen))

def paging_mode(mode: U32, value: Json.Value, token: String, seen: List<&2, String>, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>) -> Maybe<&2, History.Paging>:
  match mode value:
    case 1 Json.Number{Some{fill}}:
      Some{History.More{Catalog.Continuation{token}, seen, U32.is_eq(fill, 1), sources, blocked, radio_seen}}
    case 2 Json.JsonText{ticket}:
      do Maybe<&2, History.Paging>:
        number : Nat <- Nat.read(ticket)
        return History.Fetching{Catalog.Continuation{token}, seen, number, sources, blocked, radio_seen}
    case 3 Json.JsonText{cause}:
      Some{History.PageFailed{Catalog.Continuation{token}, seen, cause, sources, blocked, radio_seen}}
    case _ _:
      None{}

def paging_from(value: Json.Value) -> Maybe<&2, History.Paging>:
  match value:
    case Json.Array{[Json.Number{Some{0}}]}:
      Some{History.Exhausted{}}
    case Json.Array{[Json.Number{Some{mode}}, detail, Json.JsonText{token}, Json.Array{seen}, Json.Array{sources}, Json.Array{blocked}, Json.Array{radio_seen}]}:
      do Maybe<&2, History.Paging>:
        tokens : List<&2, String> <- decode_items(~String, ~decode_text, seen)
        streams : List<&2, Catalog.RadioSource> <- decode_items(~Catalog.RadioSource, ~radio_from, sources)
        excluded : List<&2, Music.TrackId> <- decode_items(~Music.TrackId, ~track_id_from, blocked)
        previous : List<&2, Music.TrackId> <- decode_items(~Music.TrackId, ~track_id_from, radio_seen)
        paging_mode(mode, detail, token, tokens, streams, excluded, previous)
    case _:
      None{}

def content_value(content: History.Content) -> String:
  match content:
    case History.Welcome{}:
      array(["0"])
    case History.Awaiting{ticket}:
      array(["1", nat_value(ticket)])
    case History.Found{rows, selected, first, notice, paging}:
      array(["2", nat_value(selected), nat_value(first), Json.quote_exact(notice), paging_value(paging), array(encode_items(~Catalog.Entry, ~entry_value, rows))])
    case History.LocalRows{selected, first}:
      array(["3", nat_value(selected), nat_value(first)])
    case History.Rejected{cause}:
      array(["4", Json.quote_exact(cause)])

def content_from(value: Json.Value) -> Maybe<&2, History.Content>:
  match value:
    case Json.Array{[Json.Number{Some{0}}]}:
      Some{History.Welcome{}}
    case Json.Array{[Json.Number{Some{1}}, Json.JsonText{ticket}]}:
      do Maybe<&2, History.Content>:
        number : Nat <- Nat.read(ticket)
        return History.Awaiting{number}
    case Json.Array{[Json.Number{Some{2}}, Json.JsonText{selected}, Json.JsonText{first}, Json.JsonText{notice}, paging, Json.Array{rows}]}:
      do Maybe<&2, History.Content>:
        index : Nat <- Nat.read(selected)
        start : Nat <- Nat.read(first)
        cursor : History.Paging <- paging_from(paging)
        items : List<&2, Catalog.Entry> <- decode_items(~Catalog.Entry, ~entry_from, rows)
        return History.Found{items, index, start, notice, cursor}
    case Json.Array{[Json.Number{Some{3}}, Json.JsonText{selected}, Json.JsonText{first}]}:
      do Maybe<&2, History.Content>:
        index : Nat <- Nat.read(selected)
        start : Nat <- Nat.read(first)
        return History.LocalRows{index, start}
    case Json.Array{[Json.Number{Some{4}}, Json.JsonText{cause}]}:
      Some{History.Rejected{cause}}
    case _:
      None{}

def target_value(target: Library.Target) -> String:
  match target:
    case Library.Liked{}:
      array(["0"])
    case Library.Custom{id}:
      array(["1", U32.show(id)])
    case Library.Artist{Library.FavoriteArtist{id, name}}:
      array(["2", Json.quote_exact(id), Json.quote_exact(name)])
    case Library.RecentlyPlayed{}:
      array(["3"])

def target_from(value: Json.Value) -> Maybe<&2, Library.Target>:
  match value:
    case Json.Array{[Json.Number{Some{0}}]}:
      Some{Library.Liked{}}
    case Json.Array{[Json.Number{Some{1}}, Json.Number{Some{id}}]}:
      Some{Library.Custom{id}}
    case Json.Array{[Json.Number{Some{2}}, Json.JsonText{id}, Json.JsonText{name}]}:
      Some{Library.Artist{Library.FavoriteArtist{id, name}}}
    case Json.Array{[Json.Number{Some{3}}]}:
      Some{Library.RecentlyPlayed{}}
    case _:
      None{}

def location_value(location: History.Location) -> String:
  match location:
    case History.StartPage{}:
      array(["0"])
    case History.SearchPage{query}:
      array(["1", Json.quote_exact(query)])
    case History.BrowsePage{title}:
      array(["2", Json.quote_exact(title)])
    case History.LocalPage{target}:
      array(["3", target_value(target)])
    case History.RecentPage{}:
      array(["4"])
    case History.GroupRadioPage{title}:
      array(["5", Json.quote_exact(title)])

def location_from(value: Json.Value) -> Maybe<&2, History.Location>:
  match value:
    case Json.Array{[Json.Number{Some{0}}]}:
      Some{History.StartPage{}}
    case Json.Array{[Json.Number{Some{1}}, Json.JsonText{query}]}:
      Some{History.SearchPage{query}}
    case Json.Array{[Json.Number{Some{2}}, Json.JsonText{title}]}:
      Some{History.BrowsePage{title}}
    case Json.Array{[Json.Number{Some{3}}, target]}:
      do Maybe<&2, History.Location>:
        value : Library.Target <- target_from(target)
        return History.LocalPage{value}
    case Json.Array{[Json.Number{Some{4}}]}:
      Some{History.RecentPage{}}
    case Json.Array{[Json.Number{Some{5}}, Json.JsonText{title}]}:
      Some{History.GroupRadioPage{title}}
    case _:
      None{}

def encode_page(page: History.Page) -> String:
  match page:
    case History.Page{location, content}:
      array([location_value(location), content_value(content)])

def page_from(value: Json.Value) -> Maybe<&2, History.Page>:
  match value:
    case Json.Array{[location, content]}:
      do Maybe<&2, History.Page>:
        place : History.Location <- location_from(location)
        body : History.Content <- content_from(content)
        return History.Page{place, body}
    case _:
      None{}

def decode_page(text: String) -> Maybe<&2, History.Page>:
  do Maybe<&2, History.Page>:
    value : Json.Value <- Json.parse(text)
    page_from(value)
