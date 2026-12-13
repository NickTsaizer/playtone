import Base
import ../application/catalog_ports.bend as Ports
import ../application/catalog_service.bend as Service
import ../catalog.bend as Catalog
import ../infrastructure/catalog_provider.bend as Provider

def probe_ipv6() -> IO(Catalog.AddressFamily):
  Provider.probe_ipv6()

def start(ticket: Nat, job: Service.Job, state: Service.State) -> IO(Service.State):
  Service.start(~Provider.fetch, ticket, job, state)

def submit(job: Service.Job, state: Service.State) -> IO(Service.State & Maybe<&2, Nat>):
  Service.submit(~Provider.fetch, job, state)

def search(query: String, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  Provider.fetch(Ports.Page{Catalog.SearchSongs{query}}, family)

def recover_cover(id: String, query: String, family: Catalog.AddressFamily) -> IO(String):
  do IO<String>:
    found : Catalog.Search <- search(String.take(String.trim(query), Catalog.query_limit()), family)
    return Catalog.cover_result(found, id)
