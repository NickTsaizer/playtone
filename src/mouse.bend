import Base

type Point is Data:
  Point{column: Nat, row: Nat}

type PointerEvent is Data:
  Hover{point: Point}
  PointerDown{point: Point}
  Drag{point: Point}
  Release{point: Point}
  RightClick{point: Point}
  Wheel{down: Bool, point: Point}

type Span is Data:
  Span{column: Nat, row: Nat, width: Nat}

type Target is Data:
  Like{generation: Nat}
  AppMenu{}
  ImportPlaylists{}
  QuitApp{}
  Search{}
  Back{}
  Forward{}
  ContextItem{index: Nat}
  Previous{}
  Toggle{}
  Next{}
  Shuffle{}
  Repeat{}
  Lyrics{}
  Seek{generation: Nat}
  Volume{}
  ResultRow{index: Nat}
  LibraryRow{index: Nat}

type Interaction is Data:
  Button{}
  Slider{}

type Region is Data:
  Region{target: Target, span: Span, kind: Interaction}

type RowClick is Data:
  RowClick{target: Target, at: Nat}

type State is Data:
  State{point: Maybe<&2, Point>, capture: Maybe<&2, Region>, last: Maybe<&2, RowClick>}

type Action is Data:
  NoneTaken{}
  Click{target: Target}
  ContextClick{target: Maybe<&2, Target>, point: Point}
  Slide{target: Target, cell: Nat, width: Nat, commit: Bool}
  ScrollBy{down: Bool, point: Point}

type Response is Data:
  Response{state: State, action: Action}

def init() -> State:
  State{None{}, None{}, None{}}

def point_at(span: Span, point: Point) -> Bool:
  match span point:
    case Span{+start, row, width} Point{+column, y}:
      Nat.is_eq(row, y) && Nat.is_le(start, column) && Nat.is_lt(column, Nat.add(start, width))

def hit_if(inside: Bool, region: Region, other: Maybe<&2, Region>) -> Maybe<&2, Region>:
  match inside:
    case True{}:
      Some{region}
    case False{}:
      other

def hit(regions: List<&2, Region>, +point: Point) -> Maybe<&2, Region>:
  match regions:
    case Nil{}:
      None{}
    case Region{target, +span, kind} <> rest:
      hit_if(point_at(span, point), Region{target, span, kind}, hit(rest, point))

def same(left: Target, right: Target) -> Bool:
  match left right:
    case Like{a} Like{b}:
      Nat.is_eq(a, b)
    case AppMenu{} AppMenu{}:
      True{}
    case ImportPlaylists{} ImportPlaylists{}:
      True{}
    case QuitApp{} QuitApp{}:
      True{}
    case Search{} Search{}:
      True{}
    case Back{} Back{}:
      True{}
    case Forward{} Forward{}:
      True{}
    case ContextItem{a} ContextItem{b}:
      Nat.is_eq(a, b)
    case Seek{a} Seek{b}:
      Nat.is_eq(a, b)
    case Previous{} Previous{}:
      True{}
    case Toggle{} Toggle{}:
      True{}
    case Next{} Next{}:
      True{}
    case Shuffle{} Shuffle{}:
      True{}
    case Repeat{} Repeat{}:
      True{}
    case Lyrics{} Lyrics{}:
      True{}
    case Volume{} Volume{}:
      True{}
    case ResultRow{a} ResultRow{b}:
      Nat.is_eq(a, b)
    case LibraryRow{a} LibraryRow{b}:
      Nat.is_eq(a, b)
    case _ _:
      False{}

def same_region(left: Region, right: Region) -> Bool:
  match left right:
    case Region{a, Span{x, y, w}, _} Region{b, Span{u, v, s}, _}:
      same(a, b) && Nat.is_eq(x, u) && Nat.is_eq(y, v) && Nat.is_eq(w, s)

def contains(regions: List<&2, Region>, +region: Region) -> Bool:
  match regions:
    case Nil{}:
      False{}
    case item <> rest:
      same_region(region, item) || contains(rest, region)

def reconcile(+state: State, regions: List<&2, Region>) -> State:
  match state:
    case State{point, Some{+capture}, last}:
      State{point, Bool.pick(Maybe<&2, Region>, contains(regions, capture), Some{capture}, None{}), last}
    case _:
      state

def is_target(region: Maybe<&2, Region>, target: Target) -> Bool:
  match region:
    case Some{Region{other, _, _}}:
      same(other, target)
    case None{}:
      False{}

def hovered(state: State, regions: List<&2, Region>) -> Maybe<&2, Region>:
  match state:
    case State{Some{point}, _, _}:
      hit(regions, point)
    case _:
      None{}

def cell_at(span: Span, point: Point) -> Nat:
  match span point:
    case Span{start, _, width} Point{column, _}:
      Nat.min(Nat.sub(width, 1n), Nat.sub(column, start))

def slide(target: Target, +span: Span, point: Point, commit: Bool) -> Action:
  match span:
    case Span{_, _, +width}:
      Slide{target, cell_at(span, point), width, commit}

def motion(capture: Maybe<&2, Region>, +point: Point, commit: Bool) -> Action:
  match capture:
    case Some{Region{target, span, Slider{}}}:
      slide(target, span, point, commit)
    case _:
      NoneTaken{}

def click_at(inside: Bool, target: Target) -> Action:
  match inside:
    case True{}:
      Click{target}
    case False{}:
      NoneTaken{}

def target_of(region: Maybe<&2, Region>) -> Maybe<&2, Target>:
  match region:
    case Some{Region{target, _, _}}:
      Some{target}
    case None{}:
      None{}

def release(capture: Maybe<&2, Region>, +point: Point, current: Maybe<&2, Region>) -> Action:
  match capture:
    case Some{Region{+target, _, Button{}}}:
      click_at(is_target(current, target), target)
    case _:
      motion(capture, point, True{})

def matching_press(region: Maybe<&2, Region>, +last: Maybe<&2, RowClick>) -> Maybe<&2, RowClick>:
  match last:
    case Some{RowClick{target, _}}:
      Bool.pick(Maybe<&2, RowClick>, is_target(region, target), last, None{})
    case None{}:
      None{}

def pressed(+region: Maybe<&2, Region>, +point: Point, last: Maybe<&2, RowClick>) -> Response:
  Response{State{Some{point}, region, matching_press(region, last)}, motion(region, point, False{})}

def released(+action: Action, point: Point, last: Maybe<&2, RowClick>) -> Response:
  match action:
    case Click{_}:
      Response{State{Some{point}, None{}, last}, action}
    case _:
      Response{State{Some{point}, None{}, None{}}, action}

def route(event: PointerEvent, state: State, regions: List<&2, Region>) -> Response:
  match event state:
    case PointerDown{+point} State{_, _, last}:
      pressed(hit(regions, point), point, last)
    case Drag{+point} State{_, +capture, last}:
      Response{State{Some{point}, capture, last}, motion(capture, point, False{})}
    case Release{+point} State{_, capture, last}:
      released(release(capture, point, hit(regions, point)), point, last)
    case Hover{point} State{_, _, last}:
      Response{State{Some{point}, None{}, last}, NoneTaken{}}
    case Wheel{down, +point} State{_, capture, _}:
      Response{State{Some{point}, capture, None{}}, ScrollBy{down, point}}
    case RightClick{+point} _:
      Response{State{Some{point}, None{}, None{}}, ContextClick{target_of(hit(regions, point)), point}}

def row_click(action: Action) -> Maybe<&2, Target>:
  match action:
    case Click{ResultRow{index}}:
      Some{ResultRow{index}}
    case Click{LibraryRow{index}}:
      Some{LibraryRow{index}}
    case _:
      None{}

def within_double_click(last: Maybe<&2, RowClick>, target: Target, now: Nat) -> Bool:
  match last:
    case Some{RowClick{prior, at}}:
      same(prior, target) && Nat.is_le(now, Nat.add(at, 350n))
    case None{}:
      False{}

def rank_click(state: State, +target: Target, +now: Nat) -> +Sigma<Bool, _ => State>:
  match state:
    case State{point, capture, last}:
      +twice = within_double_click(last, target, now)
      (twice, State{point, capture, Bool.pick(Maybe<&2, RowClick>, twice, None{}, Some{RowClick{target, now}})})

def clear_clicks(state: State) -> State:
  match state:
    case State{point, Some{Region{ResultRow{_}, _, _}}, _}:
      State{point, None{}, None{}}
    case State{point, Some{Region{LibraryRow{_}, _, _}}, _}:
      State{point, None{}, None{}}
    case State{point, capture, _}:
      State{point, capture, None{}}

def preview(state: State) -> Action:
  match state:
    case State{Some{point}, capture, _}:
      motion(capture, point, False{})
    case _:
      NoneTaken{}

type Shape is Data:
  Default{}
  Hand{}

def pointer(+state: State, regions: List<&2, Region>) -> Shape:
  match state:
    case State{_, Some{Region{_, _, Slider{}}}, _}:
      Hand{}
    case _:
      Bool.pick(Shape, Maybe.is_some(&2, Region, hovered(state, regions)), Hand{}, Default{})

def same_shape(left: Shape, right: Shape) -> Bool:
  match left right:
    case Default{} Default{}:
      True{}
    case Hand{} Hand{}:
      True{}
    case _ _:
      False{}
