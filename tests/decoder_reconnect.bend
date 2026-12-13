import Base
import ../src/decoder.bend as Decoder
import ../src/application/audio_ports.bend as AudioPorts
import ./audio_stream.bend as Capture

# The test linker redirects the fixture's HTTPS URL to this local HTTP server.
# The decoder must resume at the first missing byte and yield identical frames.

def fixture_port(listener: Listener) -> IO(Listener & Result<&1, &1, U32 & String, U32>):
  import "./fixtures/listener_port.c"

def source_bytes(pair: File & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(List<&2, U32>):
  (file, result) = pair
  do IO<List<&2, U32>>:
    File.close(file)
    IO.try(List<&2, U32>, IO.pure(Result<&1, &1, U32 & String, List<&2, U32>>, result))

def accepted(result: Listener & Poll<&1, &1, Result<&1, &1, U32 & String, Socket>, Unit>) -> IO(Listener & Socket):
  match result:
    case (listener, Ready{Done{socket}}):
      IO.pure(Listener & Socket, (listener, socket))
    case (listener, _):
      do IO<Listener & Socket>:
        Listener.close(listener)
        IO.die(Listener & Socket, 1, "HTTP fixture did not receive the expected connection.")

def accept(listener: Listener) -> IO(Listener & Socket):
  do IO<Listener & Socket>:
    result : Listener & Poll<&1, &1, Result<&1, &1, U32 & String, Socket>, Unit> <- TCP.try_accept(listener, 3500)
    accepted(result)

type Request is Type:
  Request{socket: Socket, headers: String, complete: Bool}
  Invalid{socket: Socket}

def receive(result: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, String>>, Unit>, prior: String) -> Request:
  match result:
    case (socket, Ready{Done{Some{text}}}):
      +joined = prior ++ text
      Request{socket, joined, String.contains(joined, "\r\n\r\n")}
    case (socket, _):
      Invalid{socket}

def headers(fuel: Nat, request: Request) -> IO(Request):
  match fuel request:
    case _ Request{socket, text, True{}}:
      IO.pure(Request, Request{socket, text, True{}})
    case _ Invalid{socket}:
      IO.pure(Request, Invalid{socket})
    case 0n Request{socket, _, False{}}:
      IO.pure(Request, Invalid{socket})
    case 1n+left Request{socket, prior, False{}}:
      do IO<Request>:
        result : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, String>>, Unit> <- TCP.try_recv(socket, 1024, 1000)
        headers(left, receive(result, prior))

def sent(reply: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Socket):
  match reply:
    case (socket, Done{_}):
      IO.pure(Socket, socket)
    case (socket, Fail{((code, cause), _)}):
      do IO<Socket>:
        Socket.close(socket)
        IO.die(Socket, code, cause)

def respond(valid: Bool, socket: Socket, +at: Nat, +size: Nat, body: List<&2, U32>) -> IO(Unit):
  match valid:
    case False{}:
      do IO<Unit>:
        Socket.close(socket)
        IO.die(Unit, 1, "FFmpeg did not request the expected Range offset " ++ Nat.show(at) ++ ".")
    case True{}:
      do IO<Unit>:
        head : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send(socket, "HTTP/1.1 206 Partial Content\r\nContent-Type: audio/wav\r\nAccept-Ranges: bytes\r\nContent-Range: bytes " ++ Nat.show(at) ++ "-" ++ Nat.show(Nat.sub(size, 1n)) ++ "/" ++ Nat.show(size) ++ "\r\nContent-Length: " ++ Nat.show(Nat.sub(size, at)) ++ "\r\nConnection: close\r\n\r\n")
        ready : Socket <- sent(head)
        bytes : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(ready, body)
        complete : Socket <- sent(bytes)
        Socket.close(complete)

def reply(request: Request, +at: Nat, size: Nat, bytes: List<&2, U32>) -> IO(Unit):
  match request:
    case Request{socket, text, True{}}:
      respond(String.contains(text, "Range: bytes=" ++ Nat.show(at) ++ "-\r\n"), socket, at, size, bytes)
    case Invalid{socket}:
      respond(False{}, socket, at, size, bytes)
    case Request{socket, _, False{}}:
      respond(False{}, socket, at, size, bytes)

def serve(connection: Listener & Socket, at: Nat, size: Nat, bytes: List<&2, U32>) -> IO(Listener):
  (listener, socket) = connection
  do IO<Listener>:
    request : Request <- headers(8n, Request{socket, "", False{}})
    reply(request, at, size, bytes)
    return listener

def tail_bytes(fail_again: Bool, bytes: List<&2, U32>) -> List<&2, U32>:
  match fail_again:
    case False{}:
      bytes
    case True{}:
      List.take(&2, U32, bytes, 32768n)

def complete(listener: Listener, done: Chan(Unit)) -> IO(Unit):
  do IO<Unit>:
    Listener.close(listener)
    Result<&1, &1, Unit, Unit> <- Chan.send(Unit, done, Unit{})
    return Unit{}

def empty_response(request: Request, status: String) -> IO(Unit):
  match request:
    case Request{socket, _, True{}}:
      do IO<Unit>:
        reply : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send(socket, "HTTP/1.1 " ++ status ++ "\r\nContent-Length: 0\r\nConnection: close\r\nRetry-After: 1\r\n\r\n")
        finished : Socket <- sent(reply)
        Socket.close(finished)
    case Request{socket, _, False{}}:
      do IO<Unit>:
        Socket.close(socket)
        IO.die(Unit, 1, "Incomplete HTTP request.")
    case Invalid{socket}:
      do IO<Unit>:
        Socket.close(socket)
        IO.die(Unit, 1, "Invalid HTTP request.")

def refuse(connection: Listener & Socket, done: Chan(Unit)) -> IO(Unit):
  (listener, socket) = connection
  do IO<Unit>:
    request : Request <- headers(8n, Request{socket, "", False{}})
    empty_response(request, "403 Forbidden")
    complete(listener, done)

def unavailable(connection: Listener & Socket) -> IO(Listener):
  (listener, socket) = connection
  do IO<Listener>:
    request : Request <- headers(8n, Request{socket, "", False{}})
    empty_response(request, "503 Service Unavailable")
    return listener

def outage(remaining: Nat, listener: Listener, +at: Nat, +size: Nat, +bytes: List<&2, U32>, done: Chan(Unit)) -> IO(Unit):
  match remaining:
    case 0n:
      do IO<Unit>:
        connection : Listener & Socket <- accept(listener)
        final : Listener <- serve(connection, at, size, bytes)
        complete(final, done)
    case 1n+left:
      do IO<Unit>:
        connection : Listener & Socket <- accept(listener)
        pending : Listener <- unavailable(connection)
        outage(left, pending, at, size, bytes, done)

def stream(listener: Listener, +bytes: List<&2, U32>, +cut: Nat, fail_again: Bool, retries: Nat, done: Chan(Unit)) -> IO(Unit):
  do IO<Unit>:
    +size : Nat = List.length(&2, U32, bytes)
    first : Listener & Socket <- accept(listener)
    pending : Listener <- serve(first, 0n, size, List.take(&2, U32, bytes, cut))
    outage(retries, pending, cut, size, tail_bytes(fail_again, List.drop(&2, U32, bytes, cut)), done)

def joined(result: Poll<&1, &1, Maybe<&1, Unit>, Unit>) -> IO(Unit):
  match result:
    case Ready{Some{_}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "HTTP fixture did not finish both requests.")

def ffmpeg(args: List<String>) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("ffmpeg", "-nostdin" <> "-hide_banner" <> "-loglevel" <> "error" <> "-xerror" <> args, "", 8192, 8000))
    Capture.checked(result)

type Decode is Type:
  More{reader: Decoder.Reader, reversed: List<&2, F32>, frames: U32}
  End{samples: List<&2, F32>, frames: U32}
  Failed{frames: U32, cause: String}

def bounded(valid: Bool, reader: Decoder.Reader, count: U32, samples: List<&2, F32>, reversed: List<&2, F32>, frames: U32) -> IO(Decode):
  match valid:
    case True{}:
      IO.pure(Decode, More{reader, List.append(&2, F32, List.reverse(&2, F32, samples), reversed), U32.add(frames, count)})
    case False{}:
      do IO<Decode>:
        Decoder.close_input(reader)
        IO.die(Decode, 1, "PCM read exceeded its frame limit or split a stereo frame.")

def collect_reply(result: Decoder.Reader & Result<&1, &1, U32 & String, Maybe<&2, Decoder.Block>>, reversed: List<&2, F32>, frames: U32) -> IO(Decode):
  match result:
    case (reader, Done{Some{Decoder.Block{+count, +samples}}}):
      bounded(U32.is_ge(count, 1) && U32.is_le(count, 311) && Nat.is_eq(List.length(&2, F32, samples), Nat.mul(2n, U32.to_nat(count))), reader, count, samples, reversed, frames)
    case (reader, Done{None{}}):
      do IO<Decode>:
        Decoder.close_input(reader)
        return End{List.reverse(&2, F32, reversed), frames}
    case (reader, Fail{(_, cause)}):
      do IO<Decode>:
        Decoder.close_input(reader)
        return Failed{frames, cause}

def collect(fuel: Nat, state: Decode) -> IO(Decode):
  match fuel state:
    case _ End{samples, frames}:
      IO.pure(Decode, End{samples, frames})
    case _ Failed{frames, cause}:
      IO.pure(Decode, Failed{frames, cause})
    case 0n More{reader, _, _}:
      do IO<Decode>:
        Decoder.close_input(reader)
        IO.die(Decode, 1, "The decoder did not reach EOF.")
    case 1n+left More{reader, reversed, frames}:
      do IO<Decode>:
        result : Decoder.Reader & Result<&1, &1, U32 & String, Maybe<&2, Decoder.Block>> <- Decoder.read_pcm(reader, 311)
        next : Decode <- collect_reply(result, reversed, frames)
        collect(left, next)

def decode_opened(result: Decoder.OpenResult) -> IO(Decode):
  match result:
    case Decoder.OpenFailed{cause}:
      IO.pure(Decode, Failed{0, cause})
    case Decoder.OpenCancelled{}:
      IO.die(Decode, 1, "Decode was cancelled without a stop request.")
    case Decoder.Opened{reader}:
      collect(1200n, More{reader, [], 0})

def decode(input: AudioPorts.Input) -> IO(Decode):
  do IO<Decode>:
    cancel : Chan(Unit) <- Chan.new(Unit, 1)
    result : Decoder.OpenResult <- Decoder.open_input(input, cancel)
    decode_opened(result)

def samples_equal(a: List<&2, F32>, b: List<&2, F32>) -> Bool:
  match a b:
    case Nil{} Nil{}:
      True{}
    case x <> xs y <> ys:
      F32.is_eq(x, y) && samples_equal(xs, ys)
    case _ _:
      False{}

def compare(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def match_output(first: Decode, resumed: Decode, sought: Decode) -> IO(Unit):
  match first resumed sought:
    case End{+all, full} End{got, size} End{suffix, remaining}:
      do IO<Unit>:
        compare(U32.is_eq(full, 24000) && U32.is_eq(size, 24000) && samples_equal(all, got), "Reconnect altered the decoded samples or frame count.")
        compare(U32.is_eq(remaining, 12000) && samples_equal(List.drop(&2, F32, all, 24000n), suffix), "Seek did not return the expected sample suffix.")
    case Failed{_, cause} _ _:
      IO.die(Unit, 1, "Local decode failed: " ++ cause)
    case _ Failed{_, cause} _:
      IO.die(Unit, 1, "Reconnect failed: " ++ cause)
    case _ _ Failed{_, cause}:
      IO.die(Unit, 1, "Seek failed: " ++ cause)
    case _ _ _:
      IO.die(Unit, 1, "Decoder did not finish.")

def require_midstream_error(result: Decode) -> IO(Unit):
  match result:
    case Failed{+frames, +cause}:
      do IO<Unit>:
        compare(U32.is_gt(frames, 0) && U32.is_lt(frames, 288000), "Truncated stream must fail after returning some PCM: " ++ cause)
        compare(String.starts_with(cause, "FFmpeg could not decode") && Bool.not(String.contains(cause, "playtone-test-secret")), "Decoder did not preserve the failure or leaked a signed URL.")
    case _:
      IO.die(Unit, 1, "A second interruption was accepted as clean EOF.")

def remote(port: U32) -> AudioPorts.Input:
  AudioPorts.Remote{"https://fixture.googlevideo.com/reconnect/" ++ U32.show(port) ++ "?sig=playtone-test-secret", "Playtone fixture", 0}

type Response is Data:
  Media{bytes: List<&2, U32>, cut: Nat, fail_again: Bool, retries: Nat}
  Forbidden{}
  Outage{bytes: List<&2, U32>}

def serve_response(response: Response, listener: Listener, done: Chan(Unit)) -> IO(Unit):
  match response:
    case Media{bytes, cut, fail_again, retries}:
      stream(listener, bytes, cut, fail_again, retries, done)
    case Outage{+bytes}:
      outage(5n, listener, 0n, List.length(&2, U32, bytes), bytes, done)
    case Forbidden{}:
      do IO<Unit>:
        connection : Listener & Socket <- accept(listener)
        refuse(connection, done)

def connect_bound(pair: Listener & Result<&1, &1, U32 & String, U32>, response: Response) -> IO(Decode):
  match pair:
    case (listener, Fail{(code, cause)}):
      do IO<Decode>:
        Listener.close(listener)
        IO.die(Decode, code, cause)
    case (listener, Done{number}):
      do IO<Decode>:
        +done : Chan(Unit) <- Chan.new(Unit, 1)
        IO.spawn(Unit, serve_response(response, listener, done))
        actual : Decode <- decode(remote(number))
        completed : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, done, 1000)
        joined(completed)
        return actual

def connect(response: Response) -> IO(Decode):
  do IO<Decode>:
    listener : Listener <- IO.try(Listener, TCP.listen("127.0.0.1", 0))
    bound : Listener & Result<&1, &1, U32 & String, U32> <- fixture_port(listener)
    connect_bound(bound, response)

def require_refusal(result: Decode) -> IO(Unit):
  match result:
    case Failed{0, cause}:
      compare(String.eq(cause, "Audio stream expired or was refused by YouTube (HTTP 403). Select the track again to resolve a fresh URL."), "HTTP refusal lost its status or exposed a signed URL.")
    case _:
      IO.die(Unit, 1, "HTTP refusal did not fail before returning PCM.")

def verify_outage(result: Decode, expected: U32) -> IO(Unit):
  match result:
    case End{_, frames}:
      compare(U32.is_eq(frames, expected), "Recovering from HTTP 503 lost audio.")
    case Failed{_, cause}:
      IO.die(Unit, 1, "Decoder did not recover after five HTTP 503 responses: " ++ cause)
    case _:
      IO.die(Unit, 1, "Decoder did not finish after recovering from an outage.")

def wait_on_request(request: Request, started: Chan(Unit), release: Chan(Unit)) -> IO(Unit):
  match request:
    case Request{socket, _, True{}}:
      do IO<Unit>:
        Chan.close(Unit, started)
        Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, release, 16000)
        Socket.close(socket)
    case Request{socket, _, False{}}:
      do IO<Unit>:
        Socket.close(socket)
        IO.die(Unit, 1, "Incomplete startup fixture request.")
    case Invalid{socket}:
      do IO<Unit>:
        Socket.close(socket)
        IO.die(Unit, 1, "Invalid startup fixture request.")

def hold_connection(pair: Listener & Socket, started: Chan(Unit), release: Chan(Unit)) -> IO(Unit):
  (listener, socket) = pair
  do IO<Unit>:
    request : Request <- headers(8n, Request{socket, "", False{}})
    wait_on_request(request, started, release)
    Listener.close(listener)

def stall(listener: Listener, started: Chan(Unit), release: Chan(Unit)) -> IO(Unit):
  do IO<Unit>:
    pair : Listener & Socket <- accept(listener)
    hold_connection(pair, started, release)

def request_seen(signal: Poll<&1, &1, Maybe<&1, Unit>, Unit>) -> IO(Unit):
  match signal:
    case Ready{None{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "The fixture did not receive an HTTP request before the check.")

def stop_open(should_cancel: Bool, signal: Chan(Unit)) -> IO(Unit):
  match should_cancel:
    case True{}:
      Chan.close(Unit, signal)
    case False{}:
      IO.pure(Unit, Unit{})

def verify_stalled(should_cancel: Bool, result: Poll<&1, &1, Maybe<&1, Decoder.OpenResult>, Unit>) -> IO(Unit):
  match should_cancel result:
    case True{} Ready{Some{Decoder.OpenCancelled{}}}:
      IO.pure(Unit, Unit{})
    case False{} Ready{Some{Decoder.OpenFailed{+cause}}}:
      compare(String.contains(cause, "timed out") && Bool.not(String.contains(cause, "playtone-test-secret")), "Startup did not return a safe timeout error: " ++ cause)
    case _ Ready{Some{Decoder.Opened{reader}}}:
      do IO<Unit>:
        Decoder.close_input(reader)
        IO.die(Unit, 1, "The stalled HTTP fixture unexpectedly opened.")
    case True{} _:
      IO.die(Unit, 1, "Stopping did not cancel FFmpeg within two seconds of the request.")
    case False{} _:
      IO.die(Unit, 1, "FFmpeg startup exceeded its retry budget.")

def check_stall_bound(pair: Listener & Result<&1, &1, U32 & String, U32>, +should_cancel: Bool) -> IO(Unit):
  match pair:
    case (listener, Fail{(code, cause)}):
      do IO<Unit>:
        Listener.close(listener)
        IO.die(Unit, code, cause)
    case (listener, Done{number}):
      do IO<Unit>:
        +started : Chan(Unit) <- Chan.new(Unit, 1)
        +release : Chan(Unit) <- Chan.new(Unit, 1)
        server : Chan(Unit) <- IO.fork(Unit, stall(listener, started, release))
        +cancel : Chan(Unit) <- Chan.new(Unit, 1)
        opened : Chan(Decoder.OpenResult) <- IO.fork(Decoder.OpenResult, Decoder.open_input(remote(number), cancel))
        seen : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, started, 3500)
        request_seen(seen)
        stop_open(should_cancel, cancel)
        result : Poll<&1, &1, Maybe<&1, Decoder.OpenResult>, Unit> <- Chan.try_recv(Decoder.OpenResult, opened, Bool.pick(U32, should_cancel, 2000, 14000))
        Chan.close(Unit, release)
        IO.join(Unit, server)
        verify_stalled(should_cancel, result)

def check_stall(should_cancel: Bool) -> IO(Unit):
  do IO<Unit>:
    listener : Listener <- IO.try(Listener, TCP.listen("127.0.0.1", 0))
    bound : Listener & Result<&1, &1, U32 & String, U32> <- fixture_port(listener)
    check_stall_bound(bound, should_cancel)

def run(+scratch: String) -> IO(Unit):
  do IO<Unit>:
    +wav : String = scratch ++ "/signal.wav"
    ffmpeg(["-f", "lavfi", "-i", "sine=frequency=523.25:sample_rate=48000:duration=0.5", "-ac", "2", "-c:a", "pcm_s16le", wav])
    baseline : Decode <- decode(AudioPorts.Local{wav, 0})
    sought : Decode <- decode(AudioPorts.Local{wav, 250})

    file : File <- IO.try(File, File.open(wav, "r"))
    read : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(file, 131072)
    +bytes : List<&2, U32> <- source_bytes(read)
    actual : Decode <- connect(Media{bytes, 49152n, False{}, 0n})
    match_output(baseline, actual, sought)
    recovered : Decode <- connect(Outage{bytes})
    verify_outage(recovered, 24000)
    denied : Decode <- connect(Forbidden{})
    require_refusal(denied)
    check_stall(True{})
    check_stall(False{})

    # Cut beyond FFmpeg's startup probe so these failures happen after PCM is available.
    +long_wav : String = scratch ++ "/long.wav"
    ffmpeg(["-f", "lavfi", "-i", "sine=frequency=523.25:sample_rate=48000:duration=6", "-ac", "2", "-c:a", "pcm_s16le", long_wav])
    long_file : File <- IO.try(File, File.open(long_wav, "r"))
    long_read : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(long_file, 1200000)
    +long_bytes : List<&2, U32> <- source_bytes(long_read)
    midstream : Decode <- connect(Media{long_bytes, 1097728n, False{}, 5n})
    verify_outage(midstream, 288000)
    failed : Decode <- connect(Media{long_bytes, 1097728n, True{}, 0n})
    require_midstream_error(failed)
    IO.print("Linked FFmpeg preserved PCM across a reconnect and seek, recovered after five HTTP 503 responses, and reported failures without exposing the signed URL. Stalled startup cancelled promptly and timed out within its retry budget.")

def args(values: List<String>) -> IO(Unit):
  match values:
    case _ <> scratch <> Nil{}:
      run(scratch)
    case _:
      IO.die(Unit, 2, "Pass an empty absolute scratch directory.")

def main() -> IO(Unit):
  do IO<Unit>:
    values : List<String> <- IO.args()
    args(values)
