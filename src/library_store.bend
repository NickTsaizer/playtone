import Base
import ./json.bend as Json
import ./library.bend as Library
import ./safe_text.bend as Text
import ./ytmusic.bend as Music

type Commit is Data:
  Saved{data: Library.Library, warning: String}
  SaveFailed{cause: String}

def optional(value: Maybe<&2, String>) -> String:
  match value:
    case Some{text}:
      text
    case None{}:
      ""

def optional_seconds(value: Maybe<&2, U32>) -> String:
  match value:
    case Some{seconds}:
      U32.show(seconds)
    case None{}:
      ""

def quote_array(values: List<&2, String>) -> String:
  "[" ++ String.join(values, ",") ++ "]"

def encode_track(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, title, artist, _, album, duration}:
      quote_array([Json.quote(id), Json.quote(title), Json.quote(artist), Json.quote(optional(album)), Json.quote(optional_seconds(duration))])

def encoded_tracks(items: List<&2, Music.Track>) -> List<&2, String>:
  match items:
    case Nil{}:
      []
    case track <> rest:
      encode_track(track) <> encoded_tracks(rest)

def encode_artist(artist: Library.FavoriteArtist) -> String:
  match artist:
    case Library.FavoriteArtist{id, name}:
      quote_array([Json.quote(id), Json.quote(name)])

def encoded_artists(items: List<&2, Library.FavoriteArtist>) -> List<&2, String>:
  match items:
    case Nil{}:
      []
    case artist <> rest:
      encode_artist(artist) <> encoded_artists(rest)

def encoded_playlists(items: List<&2, Library.Playlist>) -> List<&2, String>:
  match items:
    case Nil{}:
      []
    case Library.Playlist{id, name, tracks} <> rest:
      quote_array([Json.quote(U32.show(id)), Json.quote(name), quote_array(encoded_tracks(tracks))]) <> encoded_playlists(rest)

def encode(db: Library.Library) -> String:
  match db:
    case Library.Library{next, liked, artists, items}:
      quote_array(["\"playtone-library-2\"", Json.quote(U32.show(next)), quote_array(encoded_tracks(liked)), quote_array(encoded_artists(artists)), quote_array(encoded_playlists(items))]) ++ "\n"

def album(text: String) -> Maybe<&2, String>:
  match text:
    case "":
      None{}
    case value:
      Some{value}

def duration(text: String) -> Maybe<&2, Maybe<&2, U32>>:
  match text:
    case "":
      Some{None{}}
    case value:
      do Maybe<&2, Maybe<&2, U32>>:
        seconds : U32 <- U32.read(value)
        return Some{seconds}

def validated_track(ok: Bool, track: Music.Track) -> Maybe<&2, Music.Track>:
  match ok:
    case True{}:
      Some{track}
    case False{}:
      None{}

def decode_track(value: Json.Value) -> Maybe<&2, Music.Track>:
  match value:
    case Json.Array{Json.JsonText{id} <> Json.JsonText{title} <> Json.JsonText{artist} <> Json.JsonText{record} <> Json.JsonText{time} <> Nil{}}:
      do Maybe<&2, Music.Track>:
        seconds : Maybe<&2, U32> <- duration(time)
        +track : Music.Track = Music.Track{Music.TrackId{id}, title, artist, None{}, album(record), seconds}
        validated_track(Library.valid_track(track), track)
    case _:
      None{}

def unique_track(track: Maybe<&2, Music.Track>, +previous: List<&2, Music.Track>) -> Maybe<&2, List<&2, Music.Track>>:
  match track:
    case None{}:
      None{}
    case Some{+value}:
      Bool.pick(Maybe<&2, List<&2, Music.Track>>, Library.has_track(previous, Library.track_id(value)), None{}, Some{value <> previous})

def decoded_tracks(values: List<&2, Json.Value>, state: Maybe<&2, List<&2, Music.Track>>) -> Maybe<&2, List<&2, Music.Track>>:
  match values state:
    case _ None{}:
      None{}
    case Nil{} Some{items}:
      Some{List.reverse(&2, Music.Track, items)}
    case head <> rest Some{items}:
      decoded_tracks(rest, unique_track(decode_track(head), items))

def decode_artist(value: Json.Value) -> Maybe<&2, Library.FavoriteArtist>:
  match value:
    case Json.Array{Json.JsonText{id} <> Json.JsonText{name} <> Nil{}}:
      +artist : Library.FavoriteArtist = Library.FavoriteArtist{id, name}
      Bool.pick(Maybe<&2, Library.FavoriteArtist>, Library.valid_artist(artist), Some{artist}, None{})
    case _:
      None{}

def favorite_artist_id(artist: Library.FavoriteArtist) -> String:
  match artist:
    case Library.FavoriteArtist{id, _}:
      id

def unique_artist_if(found: Bool, value: Library.FavoriteArtist, previous: List<&2, Library.FavoriteArtist>) -> Maybe<&2, List<&2, Library.FavoriteArtist>>:
  match found:
    case True{}:
      None{}
    case False{}:
      Some{value <> previous}

def unique_artist(artist: Maybe<&2, Library.FavoriteArtist>, +previous: List<&2, Library.FavoriteArtist>) -> Maybe<&2, List<&2, Library.FavoriteArtist>>:
  match artist:
    case None{}:
      None{}
    case Some{+value}:
      unique_artist_if(Library.has_favorite_artist(previous, favorite_artist_id(value)), value, previous)

def decoded_artists(values: List<&2, Json.Value>, state: Maybe<&2, List<&2, Library.FavoriteArtist>>) -> Maybe<&2, List<&2, Library.FavoriteArtist>>:
  match values state:
    case _ None{}:
      None{}
    case Nil{} Some{items}:
      Some{List.reverse(&2, Library.FavoriteArtist, items)}
    case head <> rest Some{items}:
      decoded_artists(rest, unique_artist(decode_artist(head), items))

def playlist_if(valid: Bool, id: U32, name: String, tracks: List<&2, Music.Track>) -> Maybe<&2, Library.Playlist>:
  match valid:
    case True{}:
      Some{Library.Playlist{id, name, tracks}}
    case False{}:
      None{}

def lacks_id(found: Maybe<&2, Library.Playlist>) -> Bool:
  match found:
    case None{}:
      True{}
    case Some{_}:
      False{}

def decoded_playlist(value: Json.Value, previous: List<&2, Library.Playlist>, next: U32) -> Maybe<&2, Library.Playlist>:
  match value:
    case Json.Array{Json.JsonText{id} <> Json.JsonText{+name} <> Json.Array{rows} <> Nil{}}:
      do Maybe<&2, Library.Playlist>:
        +number : U32 <- U32.read(id)
        tracks : List<&2, Music.Track> <- decoded_tracks(rows, Some{[]})
        +prior : List<&2, Library.Playlist> = previous
        playlist_if(U32.is_lt(0, number) && U32.is_lt(number, next) && Library.valid_name(name) && lacks_id(Library.find(prior, number)) && Bool.not(Library.name_taken(prior, 0, name)), number, name, tracks)
    case _:
      None{}

def accumulate_playlist(item: Maybe<&2, Library.Playlist>, tail: List<&2, Library.Playlist>) -> Maybe<&2, List<&2, Library.Playlist>>:
  match item:
    case Some{value}:
      Some{value <> tail}
    case None{}:
      None{}

def decoded_playlists(values: List<&2, Json.Value>, state: Maybe<&2, List<&2, Library.Playlist>>, +next: U32) -> Maybe<&2, List<&2, Library.Playlist>>:
  match values state:
    case _ None{}:
      None{}
    case Nil{} Some{items}:
      Some{List.reverse(&2, Library.Playlist, items)}
    case item <> rest Some{+items}:
      decoded_playlists(rest, accumulate_playlist(decoded_playlist(item, items, next), items), next)

def library_if(valid: Bool, db: Library.Library) -> Maybe<&2, Library.Library>:
  match valid:
    case True{}:
      Some{db}
    case False{}:
      None{}

def decoded_v1(value: Maybe<&2, Json.Value>) -> Maybe<&2, Library.Library>:
  match value:
    case Some{Json.Array{Json.JsonText{"playtone-library-1"} <> Json.JsonText{number} <> Json.Array{liked} <> Json.Array{lists} <> Nil{}}}:
      do Maybe<&2, Library.Library>:
        +next : U32 <- U32.read(number)
        tracks : List<&2, Music.Track> <- decoded_tracks(liked, Some{[]})
        +playlists : List<&2, Library.Playlist> <- decoded_playlists(lists, Some{[]}, next)
        +db : Library.Library = Library.Library{next, tracks, [], playlists}
        library_if(U32.is_lt(0, next) && Nat.is_le(List.length(&2, Library.Playlist, playlists), Library.playlist_limit()) && Nat.is_le(Library.total(db), Library.track_limit()), db)
    case _:
      None{}

def decoded_v2(value: Maybe<&2, Json.Value>) -> Maybe<&2, Library.Library>:
  match value:
    case Some{Json.Array{Json.JsonText{"playtone-library-2"} <> Json.JsonText{number} <> Json.Array{liked} <> Json.Array{artists} <> Json.Array{lists} <> Nil{}}}:
      do Maybe<&2, Library.Library>:
        +next : U32 <- U32.read(number)
        tracks : List<&2, Music.Track> <- decoded_tracks(liked, Some{[]})
        +favorite_artists : List<&2, Library.FavoriteArtist> <- decoded_artists(artists, Some{[]})
        +playlists : List<&2, Library.Playlist> <- decoded_playlists(lists, Some{[]}, next)
        +db : Library.Library = Library.Library{next, tracks, favorite_artists, playlists}
        library_if(U32.is_lt(0, next) && Nat.is_le(List.length(&2, Library.Playlist, playlists), Library.playlist_limit()) && Nat.is_le(Library.total(db), Library.track_limit()), db)
    case _:
      None{}

def decoded(value: Maybe<&2, Json.Value>) -> Maybe<&2, Library.Library>:
  match value:
    case Some{Json.Array{Json.JsonText{"playtone-library-1"} <> _}}:
      decoded_v1(value)
    case Some{Json.Array{Json.JsonText{"playtone-library-2"} <> _}}:
      decoded_v2(value)
    case _:
      None{}

def decoded_result(value: Maybe<&2, Library.Library>) -> Result<&2, &2, String, Library.Library>:
  match value:
    case Some{db}:
      Done{db}
    case None{}:
      Fail{"Library file has invalid or unsupported data."}

def decode(text: String) -> Result<&2, &2, String, Library.Library>:
  decoded_result(decoded(Json.parse(text)))

def file_name(dir: String) -> String:
  dir ++ "/library.json"

def max_bytes() -> U32:
  2097152

def read_contents(result: Result<&1, &1, U32 & String, String>) -> Result<&2, &2, String, Library.Library>:
  match result:
    case Done{text}:
      decode(text)
    case Fail{(_, cause)}:
      Fail{"Could not read library: " ++ cause}

def closed_read(pair: File & Result<&1, &1, U32 & String, String>) -> IO(Result<&2, &2, String, Library.Library>):
  (file, result) = pair
  do IO<Result<&2, &2, String, Library.Library>>:
    File.close(file)
    return read_contents(result)

def bounded_read(valid: Bool, file: File) -> IO(Result<&2, &2, String, Library.Library>):
  match valid:
    case False{}:
      do IO<Result<&2, &2, String, Library.Library>>:
        File.close(file)
        return Fail{"Library file exceeds 2 MiB."}
    case True{}:
      do IO<Result<&2, &2, String, Library.Library>>:
        read : File & Result<&1, &1, U32 & String, String> <- File.read(file, max_bytes())
        closed_read(read)

def checked_size(pair: File & Result<&1, &1, U32 & String, U32>) -> IO(Result<&2, &2, String, Library.Library>):
  match pair:
    case (file, Done{size}):
      bounded_read(U32.is_le(size, max_bytes()), file)
    case (file, Fail{(_, cause)}):
      do IO<Result<&2, &2, String, Library.Library>>:
        File.close(file)
        return Fail{"Could not read library size: " ++ cause}

def opened(result: Result<&1, &1, U32 & String, File>) -> IO(Result<&2, &2, String, Library.Library>):
  match result:
    case Done{file}:
      do IO<Result<&2, &2, String, Library.Library>>:
        info : File & Result<&1, &1, U32 & String, U32> <- File.size(file)
        checked_size(info)
    case Fail{(2, _)}:
      IO.pure(Result<&2, &2, String, Library.Library>, Done{Library.empty()})
    case Fail{(_, cause)}:
      IO.pure(Result<&2, &2, String, Library.Library>, Fail{"Could not open library: " ++ cause})

def load(directory: String) -> IO(Result<&2, &2, String, Library.Library>):
  do IO<Result<&2, &2, String, Library.Library>>:
    file : Result<&1, &1, U32 & String, File> <- File.open(file_name(directory), "r")
    opened(file)

def validate_path(valid: Bool, value: String, suffix: String) -> Result<&2, &2, String, String>:
  match valid:
    case True{}:
      Done{value ++ suffix}
    case False{}:
      Fail{"Library requires an absolute XDG_DATA_HOME or HOME path without control characters."}

def path(+value: String, suffix: String) -> Result<&2, &2, String, String>:
  validate_path(String.starts_with(value, "/") && Text.has_no_controls(value), value, suffix)

def home_path(home: Result<&1, &1, U32 & String, String>) -> Result<&2, &2, String, String>:
  match home:
    case Done{value}:
      path(value, "/.local/share/playtone")
    case Fail{(_, cause)}:
      Fail{"Could not locate the library: " ++ cause}

def choose_nonempty(empty: Bool, value: String) -> IO(Result<&2, &2, String, String>):
  match empty:
    case False{}:
      IO.pure(Result<&2, &2, String, String>, path(value, "/playtone"))
    case True{}:
      do IO<Result<&2, &2, String, String>>:
        home : Result<&1, &1, U32 & String, String> <- IO.get_env("HOME")
        return home_path(home)

def choose_directory(xdg: Result<&1, &1, U32 & String, String>) -> IO(Result<&2, &2, String, String>):
  match xdg:
    case Done{+value}:
      choose_nonempty(String.is_empty(value), value)
    case Fail{(2, _)}:
      choose_nonempty(True{}, "")
    case Fail{(_, cause)}:
      IO.pure(Result<&2, &2, String, String>, Fail{"Could not read XDG_DATA_HOME: " ++ cause})

def directory() -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    xdg : Result<&1, &1, U32 & String, String> <- IO.get_env("XDG_DATA_HOME")
    choose_directory(xdg)

def command_result(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Result<&2, &2, String, String>:
  match result:
    case Done{(0, (out, _))}:
      Done{out}
    case Done{(status, (_, err))}:
      Fail{"exit " ++ U32.show(status) ++ ": " ++ String.trim(err)}
    case Fail{(_, cause)}:
      Fail{cause}

def command(program: String, args: List<String>) -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run(program, args, "", 8192, 5000)
    return command_result(result)

def with_cleanup(result: Result<&2, &2, String, String>, cause: String) -> Result<&2, &2, String, Unit>:
  match result:
    case Done{_}:
      Fail{cause}
    case Fail{detail}:
      Fail{cause ++ "; could not remove temporary file: " ++ detail}

def discard(temporary: String, cause: String) -> IO(Result<&2, &2, String, Unit>):
  do IO<Result<&2, &2, String, Unit>>:
    removed : Result<&2, &2, String, String> <- command("/usr/bin/rm", ["-f", "--", temporary])
    return with_cleanup(removed, cause)

def renamed(result: Result<&2, &2, String, String>, temporary: String) -> IO(Result<&2, &2, String, Unit>):
  match result:
    case Done{_}:
      IO.pure(Result<&2, &2, String, Unit>, Done{Unit{}})
    case Fail{cause}:
      discard(temporary, "Could not replace library: " ++ cause)

def synced(result: Result<&2, &2, String, String>, +temporary: String, destination: String) -> IO(Result<&2, &2, String, Unit>):
  match result:
    case Done{_}:
      do IO<Result<&2, &2, String, Unit>>:
        moved : Result<&2, &2, String, String> <- command("/usr/bin/mv", ["-T", "--", temporary, destination])
        renamed(moved, temporary)
    case Fail{cause}:
      discard(temporary, "Could not sync library: " ++ cause)

def written(pair: File & Result<&1, &1, U32 & String, Unit>, +temporary: String, destination: String) -> IO(Result<&2, &2, String, Unit>):
  match pair:
    case (file, Done{_}):
      do IO<Result<&2, &2, String, Unit>>:
        File.close(file)
        result : Result<&2, &2, String, String> <- command("/usr/bin/sync", ["--", temporary])
        synced(result, temporary, destination)
    case (file, Fail{(_, cause)}):
      do IO<Result<&2, &2, String, Unit>>:
        File.close(file)
        discard(temporary, "Could not write library: " ++ cause)

def open_temporary(open: Result<&1, &1, U32 & String, File>, db: Library.Library, temporary: String, destination: String) -> IO(Result<&2, &2, String, Unit>):
  match open:
    case Done{file}:
      do IO<Result<&2, &2, String, Unit>>:
        result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, encode(db))
        written(result, temporary, destination)
    case Fail{(_, cause)}:
      discard(temporary, "Could not open temporary library: " ++ cause)

def write_temporary(result: Result<&2, &2, String, String>, db: Library.Library, destination: String) -> IO(Result<&2, &2, String, Unit>):
  match result:
    case Done{value}:
      do IO<Result<&2, &2, String, Unit>>:
        +temporary : String = String.trim_end(value)
        file : Result<&1, &1, U32 & String, File> <- File.open(temporary, "w")
        open_temporary(file, db, temporary, destination)
    case Fail{cause}:
      IO.pure(Result<&2, &2, String, Unit>, Fail{"Could not create temporary library: " ++ cause})

def persist(+directory: String, db: Library.Library) -> IO(Result<&2, &2, String, Unit>):
  do IO<Result<&2, &2, String, Unit>>:
    temporary : Result<&2, &2, String, String> <- command("/usr/bin/mktemp", ["--", directory ++ "/.library.XXXXXXXXXX"])
    write_temporary(temporary, db, file_name(directory))

def published(result: Result<&2, &2, String, Unit>, db: Library.Library) -> Commit:
  match result:
    case Done{_}:
      Saved{db, ""}
    case Fail{cause}:
      SaveFailed{cause}

def persist_update(result: Result<&2, &2, String, Library.Library>, directory: String) -> IO(Commit):
  match result:
    case Done{+db}:
      do IO<Commit>:
        result : Result<&2, &2, String, Unit> <- persist(directory, db)
        return published(result, db)
    case Fail{cause}:
      IO.pure(Commit, SaveFailed{cause})

def apply_update(result: Result<&2, &2, String, Library.Library>, directory: String, edit: Library.Command) -> IO(Commit):
  match result:
    case Done{db}:
      persist_update(Library.apply(db, edit), directory)
    case Fail{cause}:
      IO.pure(Commit, SaveFailed{cause})

def unlocked(result: Result<&2, &2, String, String>, committed: Commit) -> Commit:
  match result committed:
    case Done{_} outcome:
      outcome
    case Fail{cause} Saved{db, _}:
      Saved{db, "Saved, but could not release library lock: " ++ cause}
    case Fail{cause} SaveFailed{original}:
      SaveFailed{original ++ "; could not release library lock: " ++ cause}

def locked(lock: Result<&2, &2, String, String>, +directory: String, lock_path: String, edit: Library.Command) -> IO(Commit):
  match lock:
    case Done{_}:
      do IO<Commit>:
        loaded : Result<&2, &2, String, Library.Library> <- load(directory)
        committed : Commit <- apply_update(loaded, directory, edit)
        released : Result<&2, &2, String, String> <- command("/usr/bin/rmdir", ["--", lock_path])
        return unlocked(released, committed)
    case Fail{cause}:
      IO.pure(Commit, SaveFailed{"Could not lock library: " ++ cause})

def lock_after(result: Result<&2, &2, String, String>, +directory: String, edit: Library.Command) -> IO(Commit):
  match result:
    case Done{_}:
      do IO<Commit>:
        +lock_path : String = directory ++ "/.library-lock"
        lock : Result<&2, &2, String, String> <- command("/usr/bin/mkdir", ["-m", "700", "--", lock_path])
        locked(lock, directory, lock_path, edit)
    case Fail{cause}:
      IO.pure(Commit, SaveFailed{"Could not create library directory: " ++ cause})

def update(+directory: String, edit: Library.Command) -> IO(Commit):
  do IO<Commit>:
    created : Result<&2, &2, String, String> <- command("/usr/bin/mkdir", ["-p", "-m", "700", "--", directory])
    lock_after(created, directory, edit)