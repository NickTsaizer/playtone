#ifdef CID(decode_lyricsfile)
#include <yaml.h>

#define LYRIC_BYTES (256u * 1024u)
#define LYRIC_LINES 1024u
#define LYRIC_WORDS 8192u

// Timestamps are stored as U32 milliseconds. The limit also stands for
// an open end when neither a following timestamp nor an explicit end exists.
static const int64_t lyric_limit = UINT32_MAX;

typedef struct {
  char *input;
  u64 length;
  yaml_document_t doc;
  bool loaded;
} LyricsfileWork;

static yaml_node_t *lyric_field(yaml_document_t *doc, yaml_node_t *map, const char *key) {
  if (!map || map->type != YAML_MAPPING_NODE) return NULL;
  const size_t length = strlen(key);
  yaml_node_pair_t *pair = map->data.mapping.pairs.start;
  yaml_node_pair_t *top = map->data.mapping.pairs.top;
  if (top - pair > 32) return NULL;
  for (; pair != top; ++pair) {
    yaml_node_t *name = yaml_document_get_node(doc, pair->key);
    if (name && name->type == YAML_SCALAR_NODE && name->data.scalar.length == length &&
        memcmp(name->data.scalar.value, key, length) == 0) {
      return yaml_document_get_node(doc, pair->value);
    }
  }
  return NULL;
}

static bool lyric_integer(yaml_node_t *node, bool signed_value, int64_t *out) {
  if (!node || node->type != YAML_SCALAR_NODE) return false;
  const unsigned char *text = node->data.scalar.value;
  size_t length = node->data.scalar.length;
  bool negative = length && text[0] == '-';
  if (negative && !signed_value) return false;
  size_t i = negative ? 1 : 0;
  if (i == length || length - i > 10) return false;
  int64_t value = 0;
  for (; i < length; ++i) {
    if (text[i] < '0' || text[i] > '9') return false;
    value = value * 10 + (text[i] - '0');
  }
  if (value > lyric_limit) return false;
  *out = negative ? -value : value;
  return true;
}

static bool lyric_scalar(yaml_node_t *text, size_t *budget) {
  if (!text || text->type != YAML_SCALAR_NODE || text->data.scalar.length > *budget)
    return false;
  *budget -= text->data.scalar.length;
  return true;
}

static Term lyric_string(Env e, yaml_node_t *text) {
  return io_str(e, (const char *)text->data.scalar.value, text->data.scalar.length);
}

static Term lyric_time(int64_t time, int64_t offset) {
  if (time == lyric_limit) return UINT32_MAX;
  int64_t shifted = time + offset;
  if (shifted < 0) return 0;
  return (Term)(shifted < lyric_limit ? shifted : lyric_limit);
}

static Term lyric_triple(Env e, u64 cid, Term first, Term second, Term third) {
  u64 at = heap_alloc(e, 2);
  e.mem[at] = io_seal(e, first, cid);
  e.mem[at + 1] = io_seal(e, second, cid);
  e.mem[at + 2] = io_seal(e, third, cid);
  return term_ctr(cid, at);
}

static bool lyric_words(Env e, yaml_document_t *doc, yaml_node_t *seq, int64_t offset,
    int64_t line_start, int64_t line_end, size_t *count, size_t *bytes, Term *out) {
  if (seq->type != YAML_SEQUENCE_NODE) return false;
  yaml_node_item_t *first = seq->data.sequence.items.start;
  yaml_node_item_t *item = seq->data.sequence.items.top;
  if ((size_t)(item - first) > *count) return false;
  *count -= (size_t)(item - first);
  int64_t next = line_end;
  for (; item != first;) {
    yaml_node_t *map = yaml_document_get_node(doc, *--item);
    yaml_node_t *text = lyric_field(doc, map, "text");
    yaml_node_t *stop = lyric_field(doc, map, "end_ms");
    int64_t start, end = next;
    if (!lyric_integer(lyric_field(doc, map, "start_ms"), false, &start) ||
        start < line_start || start > next ||
        (stop && (!lyric_integer(stop, false, &end) || end < start)) ||
        !lyric_scalar(text, bytes)) return false;
    if (end > line_end) end = line_end;
    Term word = lyric_triple(e, CID(DecodedWord), lyric_time(start, offset), lyric_time(end, offset), lyric_string(e, text));
    *out = io_node(e, CID(Con), word, *out);
    next = start;
  }
  return true;
}

static Term lyric_lines(Env e, yaml_document_t *doc) {
  Term none = term_pak(CID(None), 0);
  yaml_node_t *root = yaml_document_get_root_node(doc);
  yaml_node_t *version = lyric_field(doc, root, "version");
  if (!version || version->type != YAML_SCALAR_NODE || version->data.scalar.length != 3 ||
      memcmp(version->data.scalar.value, "1.0", 3) != 0) return none;
  yaml_node_t *lines = lyric_field(doc, root, "lines");
  if (!lines || lines->type != YAML_SEQUENCE_NODE) return none;
  yaml_node_t *meta = lyric_field(doc, root, "metadata");
  yaml_node_t *shift = lyric_field(doc, meta, "offset_ms");
  int64_t offset = 0;
  if (shift && !lyric_integer(shift, true, &offset)) return none;

  yaml_node_item_t *first = lines->data.sequence.items.start;
  yaml_node_item_t *item = lines->data.sequence.items.top;
  if ((size_t)(item - first) > LYRIC_LINES) return none;
  size_t word_count = LYRIC_WORDS, bytes = LYRIC_BYTES;
  int64_t next = lyric_limit;
  Term nil = term_pak(CID(Nil), 0), out = nil;
  for (; item != first;) {
    yaml_node_t *map = yaml_document_get_node(doc, *--item);
    yaml_node_t *stop = lyric_field(doc, map, "end_ms");
    yaml_node_t *words = lyric_field(doc, map, "words");
    int64_t start, end = next;
    if (!lyric_integer(lyric_field(doc, map, "start_ms"), false, &start) || start > next ||
        (stop && (!lyric_integer(stop, false, &end) || end < start))) return none;
    Term tokens = nil, content = term_pak(CID(SNil), 0);
    if (words && !lyric_words(e, doc, words, offset, start, end, &word_count, &bytes, &tokens)) return none;
    if (tokens == nil) {
      yaml_node_t *text = lyric_field(doc, map, "text");
      if (!lyric_scalar(text, &bytes)) return none;
      content = lyric_string(e, text);
    }
    Term line = lyric_triple(e, CID(DecodedLine), lyric_time(start, offset), content, tokens);
    out = io_node(e, CID(Con), line, out);
    next = start;
  }
  return io_box(e, CID(Some), word_count == LYRIC_WORDS ? nil : out);
}

static void lyricsfile_parse(IoWork *work) {
  LyricsfileWork *request = (void *)work->data;
  yaml_parser_t parser;
  if (request->length > LYRIC_BYTES || !yaml_parser_initialize(&parser)) return;
  yaml_parser_set_input_string(&parser, (const unsigned char *)request->input, request->length);
  if (yaml_parser_load(&parser, &request->doc)) {
    yaml_document_t tail;
    if (yaml_parser_load(&parser, &tail)) {
      request->loaded = yaml_document_get_root_node(&tail) == NULL;
      yaml_document_delete(&tail);
    }
    if (!request->loaded) yaml_document_delete(&request->doc);
  }
  yaml_parser_delete(&parser);
}

static Term lyricsfile_pack(Env e, IoWork *work) {
  LyricsfileWork *request = (void *)work->data;
  Term result = term_pak(CID(None), 0);
  if (request->loaded) {
    result = lyric_lines(e, &request->doc);
    yaml_document_delete(&request->doc);
  }
  free(request->input);
  free(request);
  return result;
}

static Term lyricsfile_run(Env e, Term *fields, IoWork *work) {
  LyricsfileWork *request = io_mem(calloc(1, sizeof(*request)));
  request->input = io_cstr(e, fields[0], &request->length);
  work->data = (void *)request;
  return io_work(work, lyricsfile_parse, lyricsfile_pack);
}

static void __attribute__((constructor)) lyricsfile_register(void) {
  io_eff(CID(decode_lyricsfile), lyricsfile_run);
}
#endif
