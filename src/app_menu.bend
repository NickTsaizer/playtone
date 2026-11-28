import Base
import ./frame.bend as Frame
import ./mouse.bend as Mouse
import ./terminal.bend as Terminal

type Menu is Data:
  Closed{}
  OnImport{}
  OnQuit{}

def opened(menu: Menu) -> Bool:
  match menu:
    case Closed{}:
      False{}
    case _:
      True{}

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
    case Closed{}:
      Mouse.AppMenu{}

def title() -> String:
  "≡ playtone"

def column() -> Nat:
  2n

def left_margin() -> Nat:
  Nat.sub(column(), 1n)

def title_width() -> Nat:
  Frame.width(title())

def label(target: Mouse.Target) -> String:
  match target:
    case Mouse.ImportPlaylists{}:
      " Import playlists"
    case Mouse.QuitApp{}:
      " Quit"
    case _:
      title()

def option_width() -> Nat:
  Nat.add(Frame.width(label(Mouse.ImportPlaylists{})), 1n)

def button() -> Mouse.Region:
  Mouse.Region{Mouse.AppMenu{}, Mouse.Span{column(), 1n, title_width()}, Mouse.Button{}}

def regions(menu: Menu) -> List<&2, Mouse.Region>:
  match menu:
    case Closed{}:
      [button()]
    case _:
      Mouse.Region{Mouse.ImportPlaylists{}, Mouse.Span{column(), 2n, option_width()}, Mouse.Button{}} <>
        Mouse.Region{Mouse.QuitApp{}, Mouse.Span{column(), 3n, option_width()}, Mouse.Button{}} <> [button()]

def hovered_item(region: Maybe<&2, Mouse.Region>) -> Maybe<&2, Menu>:
  match region:
    case Some{Mouse.Region{Mouse.ImportPlaylists{}, _, _}}:
      Some{OnImport{}}
    case Some{Mouse.Region{Mouse.QuitApp{}, _, _}}:
      Some{OnQuit{}}
    case _:
      None{}

def hover(event: Mouse.PointerEvent, targets: List<&2, Mouse.Region>) -> Maybe<&2, Menu>:
  match event:
    case Mouse.Hover{point}:
      hovered_item(Mouse.hit(targets, point))
    case _:
      None{}

def cells(width: Nat, selected: Bool, text: String) -> String:
  style = Bool.pick(String, selected, Terminal.bg_index(6) ++ Terminal.csi("30;1m"), Terminal.bg_index(8) ++ Terminal.csi("37m"))
  Terminal.csi(Nat.show(column()) ++ "G") ++ style ++ Frame.fit(width, text) ++ Terminal.csi("0m")

def overlay(menu: Menu, rows: List<&2, String>) -> List<&2, String>:
  match menu rows:
    case Closed{} _:
      rows
    case +active top <> first <> second <> rest:
      +selected = selection(active)
      top <>
        (first ++ cells(option_width(), Mouse.same(selected, Mouse.ImportPlaylists{}), label(Mouse.ImportPlaylists{}))) <>
        (second ++ cells(option_width(), Mouse.same(selected, Mouse.QuitApp{}), label(Mouse.QuitApp{}))) <> rest
    case _ _:
      rows

def paint(menu: Menu, frame: Frame.Painted) -> Frame.Painted:
  match frame:
    case Frame.Painted{size, rows}:
      Frame.Painted{size, overlay(menu, rows)}
