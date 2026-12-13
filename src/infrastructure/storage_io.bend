import Base
import ../safe_text.bend as Text

def validated_path(valid: Bool, value: String, suffix: String, cause: String) -> Result<&2, &2, String, String>:
  match valid:
    case True{}:
      Done{value ++ suffix}
    case False{}:
      Fail{cause}

def absolute_path(+value: String, suffix: String, cause: String) -> Result<&2, &2, String, String>:
  validated_path(String.starts_with(value, "/") && Text.has_no_controls(value), value, suffix, cause)

def command_result(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Result<&2, &2, String, String>:
  match result:
    case Done{(0, (out, _))}:
      Done{out}
    case Done{(status, (_, err))}:
      Fail{"exit " ++ U32.show(status) ++ ": " ++ String.trim(err)}
    case Fail{(_, cause)}:
      Fail{cause}

def command(program: String, args: List<String>) -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run(program, args, "", 8192, 5000)
    return command_result(result)
