import Base
import ../application/navigation.bend as Navigation
import ../catalog.bend as Catalog
import ../history.bend as History
import ../library.bend as Library
import ../infrastructure/session_blob.bend as Blob
import ../infrastructure/session_codec.bend as Codec

type Direction is Data:
  Back{}
  Forward{}

def Changed() -> Type:
  History.Trail & String

def stored(result: Result<&2, &2, String, U32>, ticket: Maybe<&2, Nat>) -> Result<&2, &2, String, History.PageRef>:
  match result:
    case Done{file}:
      Done{History.PageRef{file, ticket}}
    case Fail{cause}:
      Fail{"Could not save page to session storage: " ++ cause}

def archive(+page: History.Page) -> IO(Result<&2, &2, String, History.PageRef>):
  do IO<Result<&2, &2, String, History.PageRef>>:
    saved : Result<&2, &2, String, U32> <- Blob.store_page(Codec.encode_page(page))
    return stored(saved, History.pending_ticket(page))

def decoded(page: Maybe<&2, History.Page>) -> Result<&2, &2, String, History.Page>:
  match page:
    case Some{value}:
      Done{value}
    case None{}:
      Fail{"Invalid page in session storage."}

def restored(result: Result<&2, &2, String, String>) -> Result<&2, &2, String, History.Page>:
  match result:
    case Done{text}:
      decoded(Codec.decode_page(text))
    case Fail{cause}:
      Fail{"Could not read page from session storage: " ++ cause}

def restore(ref: History.PageRef) -> IO(Result<&2, &2, String, History.Page>):
  match ref:
    case History.PageRef{file, _}:
      do IO<Result<&2, &2, String, History.Page>>:
        result : Result<&2, &2, String, String> <- Blob.load_page(file)
        return restored(result)

def discard(ref: History.PageRef) -> IO(Unit):
  match ref:
    case History.PageRef{file, _}:
      Blob.discard_blob(file)

def drop_refs(items: List<&2, History.PageRef>) -> IO(Unit):
  match items:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case ref <> rest:
      do IO<Unit>:
        discard(ref)
        drop_refs(rest)

def pushed(result: Result<&2, &2, String, History.PageRef>, +trail: History.Trail, next: History.Page) -> IO(Changed()):
  match result trail:
    case Done{saved} History.Trail{+past, _, future}:
      do IO<Changed()>:
        drop_refs(future)
        drop_refs(List.drop(&2, History.PageRef, past, 63n))
        return (History.Trail{saved <> List.take(&2, History.PageRef, past, 63n), next, []}, "")
    case Fail{cause} _:
      IO.pure(Changed(), (trail, cause))

def push(+trail: History.Trail, next: History.Page) -> IO(Changed()):
  do IO<Changed()>:
    result : Result<&2, &2, String, History.PageRef> <- archive(History.current(trail))
    pushed(result, trail, next)

def moved(direction: Direction, saved: History.PageRef, page: History.Page, rest: List<&2, History.PageRef>, other: List<&2, History.PageRef>) -> History.Trail:
  match direction:
    case Back{}:
      History.Trail{rest, page, saved <> other}
    case Forward{}:
      History.Trail{saved <> other, page, rest}

def finish_move(result: Result<&2, &2, String, History.PageRef>, ref: History.PageRef, page: History.Page, direction: Direction, rest: List<&2, History.PageRef>, other: List<&2, History.PageRef>, trail: History.Trail) -> IO(Changed()):
  match result:
    case Done{saved}:
      do IO<Changed()>:
        discard(ref)
        return (moved(direction, saved, page, rest, other), "")
    case Fail{cause}:
      IO.pure(Changed(), (trail, cause))

def move_on(result: Result<&2, &2, String, History.Page>, ref: History.PageRef, direction: Direction, rest: List<&2, History.PageRef>, other: List<&2, History.PageRef>, +trail: History.Trail) -> IO(Changed()):
  match result:
    case Done{page}:
      do IO<Changed()>:
        saved : Result<&2, &2, String, History.PageRef> <- archive(History.current(trail))
        finish_move(saved, ref, page, direction, rest, other, trail)
    case Fail{cause}:
      IO.pure(Changed(), (trail, cause))

def move_to(+ref: History.PageRef, direction: Direction, rest: List<&2, History.PageRef>, other: List<&2, History.PageRef>, trail: History.Trail) -> IO(Changed()):
  do IO<Changed()>:
    result : Result<&2, &2, String, History.Page> <- restore(ref)
    move_on(result, ref, direction, rest, other, trail)

def move(+direction: Direction, +trail: History.Trail) -> IO(Changed()):
  match direction trail:
    case Back{} History.Trail{ref <> rest, _, future}:
      move_to(ref, direction, rest, future, trail)
    case Forward{} History.Trail{past, _, ref <> rest}:
      move_to(ref, direction, rest, past, trail)
    case _ _:
      IO.pure(Changed(), (trail, ""))

def navigate(intent: Maybe<&2, Navigation.Intent>, trail: History.Trail, visible: Nat, db: Library.Library) -> IO(Changed()):
  match intent:
    case Some{Navigation.Back{}}:
      move(Back{}, trail)
    case Some{Navigation.Forward{}}:
      move(Forward{}, trail)
    case Some{Navigation.Select{movement}}:
      IO.pure(Changed(), (History.position(trail, db, History.SelectRow{movement}, visible), ""))
    case None{}:
      IO.pure(Changed(), (trail, ""))

def open_local(trail: History.Trail, target: Maybe<&2, Library.Target>) -> IO(Changed()):
  match target:
    case Some{value}:
      push(trail, Navigation.local_page(value))
    case None{}:
      IO.pure(Changed(), (trail, ""))

def matches(pending: Maybe<&2, Nat>, ticket: Nat) -> Bool:
  match pending:
    case Some{value}:
      Nat.is_eq(value, ticket)
    case None{}:
      False{}

def refreshed(result: Result<&2, &2, String, History.Page>, ticket: Nat, reply: Catalog.Search) -> IO(Result<&2, &2, String, History.PageRef>):
  match result:
    case Done{page}:
      archive(History.receive_page(page, ticket, reply))
    case Fail{cause}:
      IO.pure(Result<&2, &2, String, History.PageRef>, Fail{cause})

def replace(result: Result<&2, &2, String, History.PageRef>, previous: History.PageRef, rest: List<&2, History.PageRef>) -> IO(List<&2, History.PageRef> & String):
  match result:
    case Done{ref}:
      do IO<List<&2, History.PageRef> & String>:
        discard(previous)
        return (ref <> rest, "")
    case Fail{cause}:
      IO.pure(List<&2, History.PageRef> & String, (previous <> rest, cause))

def update_saved(+ref: History.PageRef, ticket: Nat, reply: Catalog.Search, rest: List<&2, History.PageRef>) -> IO(List<&2, History.PageRef> & String):
  do IO<List<&2, History.PageRef> & String>:
    page : Result<&2, &2, String, History.Page> <- restore(ref)
    result : Result<&2, &2, String, History.PageRef> <- refreshed(page, ticket, reply)
    replace(result, ref, rest)

type SavedReply is Data:
  SavedReply{prefix: List<&2, History.PageRef>, page: History.PageRef, tail: List<&2, History.PageRef>}

def locate_refs(refs: List<&2, History.PageRef>, +ticket: Nat, +prefix: List<&2, History.PageRef>) -> Maybe<&2, SavedReply>:
  match refs:
    case Nil{}:
      None{}
    case History.PageRef{+file, +pending} <> +rest:
      +ref : History.PageRef = History.PageRef{file, pending}
      Bool.pick(Maybe<&2, SavedReply>, matches(pending, ticket), Some{SavedReply{prefix, ref, rest}}, locate_refs(rest, ticket, ref <> prefix))

def with_prefix(prefix: List<&2, History.PageRef>, edited: List<&2, History.PageRef> & String) -> List<&2, History.PageRef> & String:
  (tail, cause) = edited
  (List.append(&2, History.PageRef, List.reverse(&2, History.PageRef, prefix), tail), cause)

def update_located(found: Maybe<&2, SavedReply>, refs: List<&2, History.PageRef>, ticket: Nat, reply: Catalog.Search) -> IO(List<&2, History.PageRef> & String):
  match found:
    case Some{SavedReply{prefix, ref, rest}}:
      do IO<List<&2, History.PageRef> & String>:
        edited : List<&2, History.PageRef> & String <- update_saved(ref, ticket, reply, rest)
        return with_prefix(prefix, edited)
    case None{}:
      IO.pure(List<&2, History.PageRef> & String, (refs, ""))

def update_refs(+refs: List<&2, History.PageRef>, +ticket: Nat, reply: Catalog.Search) -> IO(List<&2, History.PageRef> & String):
  update_located(locate_refs(refs, ticket, []), refs, ticket, reply)

def resolved(back: List<&2, History.PageRef> & String, page: History.Page, forward: List<&2, History.PageRef> & String) -> Changed():
  (older, back_error) = back
  (newer, forward_error) = forward
  (History.Trail{older, page, newer}, back_error ++ forward_error)

def resolve(trail: History.Trail, +ticket: Nat, +reply: Catalog.Search) -> IO(Changed()):
  match trail:
    case History.Trail{past, page, future}:
      do IO<Changed()>:
        older : List<&2, History.PageRef> & String <- update_refs(past, ticket, reply)
        newer : List<&2, History.PageRef> & String <- update_refs(future, ticket, reply)
        return resolved(older, History.receive_page(page, ticket, reply), newer)
