; extends

; Additions to nvim-treesitter's Odin indent query (used by `=` / Ctrl+Y and
; by the indent of new lines).

; Anonymous type bodies (a struct/enum/union/bit_field written inline, e.g.
; a field's type or `Foo :: distinct struct`) indent their members like the
; named declarations do.
[
  (struct_type)
  (enum_type)
  (union_type)
  (bit_field_type)
] @indent.begin

(struct_type
  "}" @indent.branch @indent.end)

(enum_type
  "}" @indent.branch @indent.end)

(union_type
  "}" @indent.branch @indent.end)

(bit_field_type
  "}" @indent.branch @indent.end)

; The stock query leaves bit_field's closing brace out.
(bit_field_declaration
  "}" @indent.branch @indent.end)

; Braces on their own line (odinfmt's Allman style): these nodes start
; before their `{`, so the brace would otherwise be indented like a member.
; Blocks, switch statements and procedure bodies start at the `{` and need
; nothing here.
(struct_declaration
  "{" @indent.branch)

(enum_declaration
  "{" @indent.branch)

(union_declaration
  "{" @indent.branch)

(bit_field_declaration
  "{" @indent.branch)

(struct_type
  "{" @indent.branch)

(enum_type
  "{" @indent.branch)

(union_type
  "{" @indent.branch)

(bit_field_type
  "{" @indent.branch)

; A struct literal: `p := Point \` newline `{`.
(struct
  "{" @indent.branch)
