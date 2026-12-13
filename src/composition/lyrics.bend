import Base
import ../infrastructure/lyrics_provider.bend as Provider
import ../lyrics.bend as Lyrics
import ../ytmusic.bend as Music

def fetch(+track: Music.Track) -> IO(Maybe<&2, Lyrics.Song>):
  Provider.fetch(track)
