import Base
import ../application/audio_ports.bend as Ports
import ../audio_source.bend as Source
import ../decoder.bend as Decoder
import ../playback.bend as Playback
import ../ytmusic.bend as Music

def resolve_source(id: Music.TrackId, cancel: Chan(Unit)) -> IO(Ports.Resolution()):
  Source.resolve(id, cancel)

def open_audio(rate: U32) -> IO(Result<&1, &1, U32 & String, Audio>):
  Audio.open(rate)

def write_audio(audio: Audio, samples: List<&2, F32>) -> IO(Audio & U32):
  Audio.write(audio, samples)

def close_audio(audio: Audio) -> IO(Unit):
  Audio.close(audio)

def decode(input: Ports.Input, initial: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  Decoder.play(~open_audio, ~write_audio, ~close_audio, input, initial, port)
