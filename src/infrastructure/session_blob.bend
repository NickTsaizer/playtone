import Base

def write_blob(indexed: U32, text: String) -> IO(Result<&2, &2, String, U32>):
  import "./session_blob.c"

def read_blob(fd: U32, row: U32) -> IO(Result<&2, &2, String, String>):
  import "./session_blob.c"

def discard_blob(fd: U32) -> IO(Unit):
  import "./session_blob.c"

def store_page(text: String) -> IO(Result<&2, &2, String, U32>):
  write_blob(0, text)

def store_rows(text: String) -> IO(Result<&2, &2, String, U32>):
  write_blob(1, text)

def load_page(fd: U32) -> IO(Result<&2, &2, String, String>):
  read_blob(fd, 4294967295)

def load_row(fd: U32, row: U32) -> IO(Result<&2, &2, String, String>):
  read_blob(fd, row)
