import Base
import ../application/library_ports.bend as Ports
import ../application/library_service.bend as Service
import ../drift_import.bend as Drift
import ../infrastructure/library_repository.bend as Repository
import ../library.bend as Library

def open() -> IO(Result<&2, &2, String, Service.Opened>):
  do IO<Result<&2, &2, String, Service.Opened>>:
    directory : Result<&2, &2, String, String> <- Repository.directory()
    Service.open(~Repository.load, directory)

def update(directory: String, command: Library.Command) -> IO(Ports.Commit):
  Repository.update(directory, command)

def import_drift(directory: String) -> IO(Service.Import):
  do IO<Service.Import>:
    parsed : Result<&2, &2, String, Library.Command> <- Drift.read()
    Service.import_drift(~Repository.update, parsed, directory)
