import Base
import ../catalog.bend as Catalog

type Request is Data:
  Page{request: Catalog.Request}
  SearchAll{query: String}

def Fetch() -> Type:
  Request -> Catalog.AddressFamily -> IO(Catalog.Search)
