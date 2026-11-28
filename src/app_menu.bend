import Base
import ./frame.bend as Frame
import ./layout.bend as Layout
import ./mouse.bend as Mouse
import ./terminal.bend as Terminal

type Menu is Data:
  Menu{open: Bool, selected: Nat}

type Choice is Data:
  Toggle{}
  Import{}
  Quit{}

def init() -> Menu:
  Menu{False{}, 0n}

def close() -> Menu:
  init()

def toggle(menu: Menu) -> Menu:
  match menu:
    case Menu{False{}, _}:
      Menu{True{}, 0n}
    case _:
      close()

def move(down: Bool, menu: Menu) -> Menu:
  match menu:
    case Menu{True{}, 0n}:
      Menu{True{}, Bool.pick(Nat, down, 1n, 1n)}
    case Menu{True{}, _}:
      Menu{True{}, Bool.pick(Nat, down, 1n, 0n)}
    case _:
      menu

def choice(menu: Menu) -> Choice:
  match menu:
    case Menu{True{}, 0n}:
      Import{}
    case Menu{True{}, _}:
      Quit{}
    case _:
      Toggle{}

def button() -> Mouse.Span:
  Mouse.Span{1n, 1n, 10n}

def row(index: Nat) -> Mouse.Span:
  Mouse.Span{1n, Nat.add(2n, index), 18n}

def regions(menu: Menu) -> List<&2, Mouse.Region>:
  match menu:
    case Menu{False{}, _}:
      [Mouse.Region{Mouse.AppMenu{}, button(), Mouse.Button{}}]
    case Menu{True{}, _}:
      [Mouse.Region{Mouse.AppMenu{}, button(), Mouse.Button{}},
        Mouse.Region{Mouse.ImportPlaylists{}, row(0n), Mouse.Button{}},
        Mouse.Region{Mouse.QuitApp{}, row(1n), Mouse.Button{}}]

def target_choice(target: Mouse.Target) -> Maybe<&2, Choice>:
  match target:
    case Mouse.AppMenu{}:
      Some{Toggle{}}
    case Mouse.ImportPlaylists{}:
      Some{Import{}}
    case Mouse.QuitApp{}:
      Some{Quit{}}
    case _:
      None{}

def style(selected: Bool) -> String:
  Bool.pick(String, selected,
    Terminal.bg_index(6) ++ Terminal.csi("30m") ++ Terminal.csi("1m"),
    Terminal.bg_index(0) ++ Terminal.csi("37m"))

def row_cells(selected: Bool, text: String) -> String:
  style(selected) ++ Frame.fit(18n, text) ++ Terminal.csi("0m")

def overlay(width: Nat, menu: Menu) -> List<&2, String>:
  match menu:
    case Menu{False{}, _}:
      []
    case Menu{True{}, selected}:
      [Terminal.bg_index(0) ++ String.repeat(" ", width) ++ Terminal.csi("0m"),
        Frame.fit(width, row_cells(Nat.is_eq(selected, 0n), " Import playlists")),
        Frame.fit(width, row_cells(Nat.is_eq(selected, 1n), " Quit"))]

def replace(before: Nat, additions: List<&2, String>, rows: List<&2, String>) -> List<&2, String>:
  match before additions rows:
    case 0n Nil{} _:
      rows
    case 0n item <> tail _ <> rest:
      item <> replace(0n, tail, rest)
    case 1n+left _ item <> rest:
      item <> replace(left, additions, rest)
    case _ _ _:
      rows

def paint(frame: Frame.Painted, menu: Menu) -> Frame.Painted:
  match frame:
    case Frame.Painted{size, rows}:
      match size:
        case Layout.Viewport{width, _}:
          Frame.Painted{size, replace(0n, overlay(width, menu), rows)}
