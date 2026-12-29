# Changelog

This file lists the changes that matter to users of Exyaml. While the version is
0.x, a minor release may contain incompatible changes.

## 0.3.0 (2026-12-29)

This release fixes many values that did not survive a `dump` followed by a
`load`. The fixes change some of the generated YAML, and files are now read and
written in UTF-8, so please read the next section before upgrading.

### Incompatible changes

- Files given by path are read and written in UTF-8. They were treated as Latin-1
  before. Loading a file that is not valid UTF-8 raises `Exyaml.ParseError`.
  ([#2](https://github.com/khattori/exyaml/issues/2))

  Files that contain characters such as `é` and were written by Exyaml 0.2.1 or
  earlier, or saved in Latin-1 by another program, have to be converted once:

  ```elixir
  latin1 = File.read!("data.yml")
  File.write!("data.yml", :unicode.characters_to_binary(latin1, :latin1))
  ```

  Files that contain only ASCII characters need no conversion. Do not convert a
  file that is already in UTF-8, because that would garble it.

- The output of `dump`, `dump_all`, `dumps` and `dumps_all` changes for the values
  below. Tests that compare the generated YAML may need an update.

  | Value | 0.2.1 | Now |
  |---|---|---|
  | `"true"` | `true` | `'true'` |
  | `"a: b"` | `a: b` | `'a: b'` |
  | `"@a"` | `@a` | `'@a'` |
  | `[:"a: b"]` | `- a: b` | `- 'a: b'` |
  | `%{nil => 1}` | `: 1` | `null: 1` |
  | `%{"a\nb" => 1}` | block starting with `?` | `"a\nb": 1` |
  | `%{[1, 2] => "x"}` | block starting with `?` | `[1, 2]: x` |
  | `"a\r\nb"` | literal block | `"a\r\nb"` |

  The output also changes for some values that Exyaml already loaded back
  correctly:

  - A string that starts with `@` or a backtick, or that contains a byte order
    mark, is quoted. So are strings such as `"%a"`, `"---"` and `"..."` inside
    lists and maps.
  - A string such as `"a\n"` is no longer followed by an extra blank line.
  - A multi-line string whose first non-blank line starts with a tab is
    double-quoted.
  - A key longer than 1024 bytes is written with `? `, as YAML requires.

### Fixed

- Strings that look like another type or like YAML syntax are quoted, so that they
  load back as the same string.
  ([#1](https://github.com/khattori/exyaml/issues/1))
- Multi-line strings keep carriage returns, trailing line breaks and leading
  spaces, and multi-line strings, lists and maps work as map keys.
  ([#7](https://github.com/khattori/exyaml/issues/7))
- Maps with a `nil` key can be loaded back.
  ([#12](https://github.com/khattori/exyaml/issues/12))
- Atoms and `URI` structs are quoted like strings when necessary. They still load
  back as strings. ([#16](https://github.com/khattori/exyaml/issues/16))
- Characters outside Latin-1, such as Japanese, can be written to files, and a byte
  order mark at the start of a file is no longer read as part of the first key or
  value. ([#2](https://github.com/khattori/exyaml/issues/2))
- When dumping to a file fails, an existing file keeps its content and no new file
  is created. The output is written to a temporary file first, so replacing a file
  temporarily needs space for both, and access control lists and extended
  attributes of the old file are lost. There is an exception: if the path is a
  symbolic link, the file has hard links, its owner or permissions cannot be kept,
  or its directory is not writable, the finished output is copied over the file,
  and the old content can be lost if that copy fails, for example because the disk
  is full.
  ([#9](https://github.com/khattori/exyaml/issues/9))
- Files and internal processes are closed when loading or dumping fails.
  ([#19](https://github.com/khattori/exyaml/issues/19))

## 0.2.1 and earlier

See the [commit history](https://github.com/khattori/exyaml/commits/v0.2.1).
