import Base
import ./frame.bend as Frame
import ./track_group.bend as Groups
import ./mouse.bend as Mouse
import ./terminal.bend as Terminal
import ./ytmusic.bend as Music

type ContextCommand is Data:
  RenamePlaylist{}
  DeletePlaylist{}
  ConfirmDeletePlaylist{id: U32}
  CancelDeletePlaylist{}
  FavoritePlaylist{id: U32}
  UnfavoritePlaylist{id: U32}
  FavoriteTrack{track: Music.Track}
  UnfavoriteTrack{track: Music.Track}
  ToggleFavoriteArtist{id: String, name: String}
  AddTrackToPlaylist{track: Music.Track, id: U32}
  RemoveTrackFromPlaylist{track: Music.Track, id: U32}
  Recommendation{mode: Nat, group: Groups.TrackGroup, artist_id: String, title: String}

type ContextItem is Data:
  ContextItem{label: String, command: ContextCommand}

type Menu is Data:
  Closed{}
  OnImport{}
  OnQuit{}
  Context{items: List<&2, ContextItem>, selected: Nat, column: Nat, row: Nat, width: Nat, screen_width: Nat}

def opened(menu: Menu) -> Bool:
  match menu:
    case Closed{}:
      False{}
    case _:
      True{}

def is_context(menu: Menu) -> Bool:
  match menu:
    case Context{_, _, _, _, _, _}:
      True{}
    case _:
      False{}

def is_delete_confirmation(menu: Menu) -> Bool:
  match menu:
    case Context{items, _, _, _, _, _}:
      match items:
        case ContextItem{_, ConfirmDeletePlaylist{_}} <> _:
          True{}
        case _:
          False{}
    case _:
      False{}

def item_point(menu: Menu, index: Nat) -> Mouse.Point:
  match menu:
    case Context{_, _, column, row, _, _}:
      Mouse.Point{column, Nat.add(row, index)}
    case _:
      Mouse.Point{2n, 2n}

def selected_point(menu: Menu) -> Mouse.Point:
  match menu:
    case Context{_, selected, column, row, _, _}:
      Mouse.Point{column, Nat.add(row, selected)}
    case _:
      Mouse.Point{2n, 2n}

def confirmation_flags_changed(previous: Bool, next: Bool) -> Bool:
  match previous next:
    case True{} False{}:
      True{}
    case False{} True{}:
      True{}
    case _ _:
      False{}

def confirmation_changed(previous: Menu, next: Menu) -> Bool:
  confirmation_flags_changed(is_delete_confirmation(previous), is_delete_confirmation(next))

def context_closes(previous: Menu, next: Menu) -> Bool:
  match previous next:
    case Context{_, _, _, _, _, _} Context{_, _, _, _, _, _}:
      confirmation_changed(previous, next)
    case Context{_, _, _, _, _, _} other:
      Bool.not(is_context(other))
    case _ _:
      False{}

def toggle(menu: Menu) -> Menu:
  match menu:
    case Closed{}:
      OnImport{}
    case _:
      Closed{}

def selection(menu: Menu) -> Mouse.Target:
  match menu:
    case OnImport{}:
      Mouse.ImportPlaylists{}
    case OnQuit{}:
      Mouse.QuitApp{}
    case Context{_, selected, _, _, _, _}:
      Mouse.ContextItem{selected}
    case Closed{}:
      Mouse.AppMenu{}

def command_of(found: Maybe<&2, ContextItem>) -> Maybe<&2, ContextCommand>:
  match found:
    case Some{ContextItem{_, command}}:
      Some{command}
    case None{}:
      None{}

def context_command(menu: Menu, index: Nat) -> Maybe<&2, ContextCommand>:
  match menu:
    case Context{items, _, _, _, _, _}:
      command_of(List.get(&2, ContextItem, items, index))
    case _:
      None{}

def context_command_point(menu: Menu, index: Nat) -> Maybe<&2, ContextCommand> & Mouse.Point:
  match menu:
    case Context{items, selected, column, row, _, _}:
      (command_of(List.get(&2, ContextItem, items, index)), Mouse.Point{column, Nat.add(row, selected)})
    case _:
      (None{}, Mouse.Point{2n, 2n})

def title() -> String:
  "≡ playtone"

def label(target: Mouse.Target) -> String:
  match target:
    case Mouse.ImportPlaylists{}:
      " Import playlists"
    case Mouse.QuitApp{}:
      " Quit"
    case _:
      title()

def column() -> Nat:
  2n

def left_margin() -> Nat:
  Nat.sub(column(), 1n)

def title_width() -> Nat:
  Frame.width(title())

def option_width() -> Nat:
  Nat.add(Frame.width(label(Mouse.ImportPlaylists{})), 1n)

def longest_label(items: List<&2, ContextItem>) -> Nat:
  match items:
    case Nil{}:
      0n
    case ContextItem{label, _} <> rest:
      Nat.max(Frame.width(label), longest_label(rest))

def open_context_at(+items: List<&2, ContextItem>, +x: Nat, +y: Nat, +screen_width: Nat, +screen_height: Nat) -> Menu:
  +width = Nat.min(screen_width, Nat.add(longest_label(items), 2n))
  +height = List.length(&2, ContextItem, items)
  +below_fits = Nat.is_le(Nat.add(y, height), screen_height)
  +right_fits = Nat.is_le(Nat.add(x, width), screen_width)
  +column = Bool.pick(Nat, below_fits, Nat.min(x, Nat.add(Nat.sub(screen_width, width), 1n)),
    Bool.pick(Nat, right_fits, Nat.min(Nat.add(x, 1n), Nat.add(Nat.sub(screen_width, width), 1n)),
      Nat.max(1n, Nat.sub(x, width))))
  +row = Bool.pick(Nat, below_fits, Nat.add(y, 1n), Nat.min(y, Nat.add(Nat.sub(screen_height, height), 1n)))
  Context{items, 0n, column, row, width, screen_width}

def open_context(items: List<&2, ContextItem>, point: Mouse.Point, screen_width: Nat, screen_height: Nat) -> Menu:
  match point:
    case Mouse.Point{x, y}:
      open_context_at(items, x, y, screen_width, screen_height)

def button() -> Mouse.Region:
  Mouse.Region{Mouse.AppMenu{}, Mouse.Span{column(), 1n, title_width()}, Mouse.Button{}}

def context_regions(items: List<&2, ContextItem>, +index: Nat, +column: Nat, +row: Nat, +width: Nat) -> List<&2, Mouse.Region>:
  match items:
    case Nil{}:
      []
    case _ <> rest:
      Mouse.Region{Mouse.ContextItem{index}, Mouse.Span{column, Nat.add(row, index), width}, Mouse.Button{}} <>
        context_regions(rest, 1n+index, column, row, width)

def regions(menu: Menu) -> List<&2, Mouse.Region>:
  match menu:
    case Closed{}:
      [button()]
    case Context{items, _, column, row, width, _}:
      context_regions(items, 0n, column, row, width)
    case _:
      Mouse.Region{Mouse.ImportPlaylists{}, Mouse.Span{column(), 2n, option_width()}, Mouse.Button{}} <>
        Mouse.Region{Mouse.QuitApp{}, Mouse.Span{column(), 3n, option_width()}, Mouse.Button{}} <> [button()]

def hovered_item(region: Maybe<&2, Mouse.Region>, menu: Menu) -> Maybe<&2, Menu>:
  match region menu:
    case Some{Mouse.Region{Mouse.ImportPlaylists{}, _, _}} _:
      Some{OnImport{}}
    case Some{Mouse.Region{Mouse.QuitApp{}, _, _}} _:
      Some{OnQuit{}}
    case Some{Mouse.Region{Mouse.ContextItem{index}, _, _}} Context{items, _, column, row, width, screen_width}:
      Some{Context{items, index, column, row, width, screen_width}}
    case _ _:
      None{}

def hover_result(found: Maybe<&2, Mouse.Region>, menu: Menu) -> Maybe<&2, Menu>:
  match found:
    case Some{_}:
      hovered_item(found, menu)
    case None{}:
      None{}

def hover(event: Mouse.PointerEvent, targets: List<&2, Mouse.Region>, menu: Menu) -> Maybe<&2, Menu>:
  match event:
    case Mouse.Hover{point}:
      hover_result(Mouse.hit(targets, point), menu)
    case _:
      None{}

def cells(width: Nat, selected: Bool, text: String) -> String:
  style = Bool.pick(String, selected, Terminal.bg_index(6) ++ Terminal.csi("30;1m"), Terminal.bg_index(8) ++ Terminal.csi("37m"))
  style ++ Frame.fit(width, text) ++ Terminal.csi("0m")

def context_render_selected(items: List<&2, ContextItem>, +selected: Nat, +index: Nat, +column: Nat, +row: Nat, +width: Nat) -> String:
  match items:
    case Nil{}:
      ""
    case ContextItem{+label, _} <> rest:
      +line = Terminal.csi(Nat.show(row) ++ ";" ++ Nat.show(column) ++ "H") ++ cells(width, Nat.is_eq(selected, index), " " ++ label ++ " ")
      +tail = context_render_selected(rest, selected, 1n+index, column, Nat.add(row, 1n), width)
      line ++ tail

def render(menu: Menu) -> String:
  match menu:
    case Context{items, selected, column, row, width, _}:
      context_render_selected(items, selected, 0n, column, row, width)
    case _:
      ""

def move(menu: Menu, down: Bool) -> Menu:
  match menu:
    case Context{+items, +selected, +column, +row, +width, +screen_width}:
      +last = Nat.sub(List.length(&2, ContextItem, items), 1n)
      +requested = Bool.pick(Nat, down, 1n+selected, Nat.sub(selected, 1n))
      Context{items, Nat.min(requested, last), column, row, width, screen_width}
    case OnQuit{}:
      Bool.pick(Menu, down, OnQuit{}, OnImport{})
    case _:
      Bool.pick(Menu, down, OnQuit{}, OnImport{})

def paint(menu: Menu, frame: Frame.Painted) -> Frame.Painted:
  match menu frame:
    case Closed{} Frame.Painted{_, _}:
      frame
    case Context{_, _, _, _, _, _} Frame.Painted{_, _}:
      frame
    case active Frame.Painted{size, rows}:
      match rows:
        case top <> first <> second <> rest:
          +selected = selection(active)
          Frame.Painted{size,
            top <>
              (first ++ Terminal.csi("2G") ++ cells(option_width(), Mouse.same(selected, Mouse.ImportPlaylists{}), label(Mouse.ImportPlaylists{}))) <>
              (second ++ Terminal.csi("2G") ++ cells(option_width(), Mouse.same(selected, Mouse.QuitApp{}), label(Mouse.QuitApp{}))) <>
              rest}
        case _:
          frame
