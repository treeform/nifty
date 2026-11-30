/* ABI-only adapter around the frozen, compiler-generated Nifty JSON core.
 * The shared Hand C driver owns a six-field pool descriptor. Nifty orders
 * those fields differently and also has a root ID, always zero after a
 * successful parse. Pool contents and all parsing/digest algorithms are
 * supplied by json_document_nifty_core.inc without manual rewriting. */
#define JSON_DOCUMENT_NO_MAIN
#define JSON_DOCUMENT_HAND_ASM
#include "../json_document_hand.c"

#ifndef NIFTY_REALLOC
#define NIFTY_REALLOC JSON_REALLOC
#endif
#ifndef NIFTY_FREE
#define NIFTY_FREE JSON_FREE
#endif
#include "json_document_nifty_core.inc"

_Static_assert(sizeof(S_niftyModule1_s_JsonDocNode) == 56 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_kind) == 0 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_boolean) == 8 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_offset) == 16 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_limit) == 24 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_nameOffset) == 32 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_nameLimit) == 40 &&
               offsetof(S_niftyModule1_s_JsonDocNode, m_after) == 48,
               "Nifty and driver document nodes must have identical layouts");
_Static_assert(sizeof(S_niftyModule1_s_JsonDocument) == 56 &&
               offsetof(S_niftyModule1_s_JsonDocument, m_nodes) == 0 &&
               offsetof(S_niftyModule1_s_JsonDocument, m_bytes) == 24 &&
               offsetof(S_niftyModule1_s_JsonDocument, m_root) == 48 &&
               sizeof(NS_dq_oniftyModule1_s_JsonDocNode) == 24 &&
               offsetof(NS_dq_oniftyModule1_s_JsonDocNode, m_len) == 0 &&
               offsetof(NS_dq_oniftyModule1_s_JsonDocNode, m_cap) == 8 &&
               offsetof(NS_dq_oniftyModule1_s_JsonDocNode, m_data) == 16 &&
               sizeof(NS_ds) == 24 && offsetof(NS_ds, m_len) == 0 &&
               offsetof(NS_ds, m_cap) == 8 && offsetof(NS_ds, m_data) == 16,
               "Unexpected generated Nifty document layout");
_Static_assert(sizeof(S_niftyModule2_s_JsonError) == 152 &&
               offsetof(S_niftyModule2_s_JsonError, m_offset) == 0 &&
               offsetof(S_niftyModule2_s_JsonError, m_code) == 8 &&
               offsetof(S_niftyModule2_s_JsonError, m_message) == 16,
               "Unexpected generated Nifty diagnostic layout");

static S_niftyModule1_s_JsonDocument niftyDocumentView(const JsonDocument *doc) {
  return (S_niftyModule1_s_JsonDocument) {
    .m_nodes = {(int64_t)doc->length, (int64_t)doc->capacity,
                (S_niftyModule1_s_JsonDocNode *)doc->nodes},
    .m_bytes = {(int64_t)doc->byteLength, (int64_t)doc->byteCapacity, doc->bytes},
    .m_root = doc->length ? 0 : -1
  };
}

void jsonDocumentDrop(JsonDocument *doc) {
  S_niftyModule1_s_JsonDocument value = niftyDocumentView(doc);
  ni_drop_oniftyModule1_s_JsonDocument(&value);
  memset(doc, 0, sizeof(*doc));
}

bool jsonDocumentParse(const unsigned char *data, size_t length,
                       JsonDocument *doc, JsonError *error) {
  jsonDocumentDrop(doc);
  if (error) { error->offset = 0; error->message = NULL; }
  if ((!data && length) || length > INT64_MAX) {
    if (error) error->message = !data ? "Null input" : "Input length exceeds int64";
    return false;
  }
  NS_ds input = {(int64_t)length, (int64_t)length, (uint8_t *)data};
  S_niftyModule1_s_JsonDocument value = {0};
  S_niftyModule2_s_JsonError diagnostic = {0};
  bool ok = f_niftyModule1_s_parseJsonDocument(&input, &value, &diagnostic);
  if (ok) {
    doc->nodes = (JsonDocumentNode *)value.m_nodes.m_data;
    doc->length = (size_t)value.m_nodes.m_len;
    doc->capacity = (size_t)value.m_nodes.m_cap;
    doc->bytes = value.m_bytes.m_data;
    doc->byteLength = (size_t)value.m_bytes.m_len;
    doc->byteCapacity = (size_t)value.m_bytes.m_cap;
  } else {
    ni_drop_oniftyModule1_s_JsonDocument(&value);
    if (error) {
      /* The legacy API returns a borrowed diagnostic pointer. Each thread's
       * message remains valid until its next failed parse with an error sink. */
      static _Thread_local char message[129];
      size_t count = (size_t)diagnostic.m_message.m_len;
      if (count > 128) count = 128;
      memcpy(message, diagnostic.m_message.m_data, count);
      message[count] = '\0';
      error->offset = (size_t)diagnostic.m_offset;
      error->message = message;
    }
  }
  return ok;
}

uint64_t jsonDocumentDigest(const JsonDocument *doc) {
  S_niftyModule1_s_JsonDocument value = niftyDocumentView(doc);
  /* Nifty's -1 signals digest validation/allocation failure. Conversion to
   * uint64_t deliberately exposes that through the legacy ABI as UINT64_MAX. */
  return (uint64_t)f_digestDocument(&value);
}
