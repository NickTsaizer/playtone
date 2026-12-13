import Base
import ../src/application/queue_ports.bend as Ports
import ../src/infrastructure/queue_repository.bend as Repository
import ../src/queue.bend as Queue
import ../src/ytmusic.bend as Music

def batch(result: Result<&2, &2, String, U32>) -> IO(U32):
  match result:
    case Done{id}:
      IO.pure(U32, id)
    case Fail{cause}:
      IO.die(U32, 1, cause)

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def first_row(result: Result<&2, &2, String, Music.Track>) -> IO(Unit):
  match result:
    case Done{Music.Track{Music.TrackId{id}, title, artist, Some{cover}, Some{album}, Some{185}}}:
      expect(String.eq(id, "ABCDEFGHIJK") && String.eq(title, "First\n\"Song\"") && String.eq(artist, "Artist\tName") && String.eq(cover, "https://cover.example/first") && String.eq(album, "лето 界"), "Session storage changed the first track's metadata or line breaks.")
    case _:
      IO.die(Unit, 1, "Session storage did not return the first track with its metadata.")

def second_row(result: Result<&2, &2, String, Music.Track>) -> IO(Unit):
  match result:
    case Done{Music.Track{Music.TrackId{id}, title, artist, None{}, None{}, None{}}}:
      expect(String.eq(id, "LMNOPQRSTUV") && String.eq(title, "Second") && String.eq(artist, "Artist"), "Session storage changed the second track's metadata.")
    case _:
      IO.die(Unit, 1, "The indexed read did not restore the requested second track.")

def rejected(result: Result<&2, &2, String, Music.Track>, message: String) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, message)

def main() -> IO(Unit):
  do IO<Unit>:
    saved : Result<&2, &2, String, U32> <- Repository.run(Ports.Write{[
      Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First\n\"Song\"", "Artist\tName", Some{"https://cover.example/first"}, Some{"лето 界"}, Some{185}},
      Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Second", "Artist", None{}, None{}, None{}}]})
    +id : U32 <- batch(saved)
    second : Result<&2, &2, String, Music.Track> <- Repository.run(Ports.Read{Queue.TrackKey{id, 1}})
    second_row(second)
    first : Result<&2, &2, String, Music.Track> <- Repository.run(Ports.Read{Queue.TrackKey{id, 0}})
    first_row(first)
    absent : Result<&2, &2, String, Music.Track> <- Repository.run(Ports.Read{Queue.TrackKey{id, 2}})
    rejected(absent, "Session storage accepted an out-of-range row index.")
    Repository.run(Ports.Drop{id})
    retired : Result<&2, &2, String, Music.Track> <- Repository.run(Ports.Read{Queue.TrackKey{id, 0}})
    rejected(retired, "Session storage still exposed a dropped batch.")
    IO.print("Session queue storage tests passed.")