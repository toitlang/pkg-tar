// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.file
import io
import tar

import .utils

main:
  test-ustar-prefix
  test-pax
  test-non-ascii-long-name
  test-dots-in-name
  test-truncated
  test-not-a-tar

/**
Builds a raw entry as other tar implementations write it.
*/
entry --name/string --type/int --content/string="" --prefix/string="" --magic/string="ustar\x{00}00" -> ByteArray:
  header := ByteArray 512
  header.replace 0 name
  header.replace 100 "0000644\0"
  header.replace 124 ((content.size.to-string --radix=8).pad --left 11 '0')
  header.replace 148 "        "
  header[156] = type
  header.replace 257 magic
  header.replace 345 prefix
  sum := 0
  header.do: sum += it
  header.replace 148 ((sum.to-string --radix=8).pad --left 6 '0') + "\0 "
  padded := ByteArray (round-up content.size 512)
  padded.replace 0 content
  return header + padded

pax-record key/string value/string -> string:
  // The length includes its own digits.
  rest := " $key=$value\n"
  size := rest.size + 1
  while "$size$rest".size != size: size++
  return "$size$rest"

read-names bytes/ByteArray -> List:
  names := []
  (tar.Reader (io.Reader bytes)).do: | header/tar.Header _ |
    names.add header.name
  return names

test-ustar-prefix:
  prefix := "p" * 120
  expect-equals ["$prefix/file.txt", "short"]
      read-names
          (entry --name="file.txt" --prefix=prefix --type='0' --content="x")
              + (entry --name="short" --type='0')
  // The GNU format uses the same bytes for other data.
  expect-equals ["file.txt"]
      read-names
          entry --name="file.txt" --prefix="12345670" --type='0' --magic="ustar  \0"

test-pax:
  long := "dir/" + "ø" * 80 + ".txt"
  bytes := (entry --name="pax_global_header" --type='g' --content=(pax-record "comment" "1234"))
      + (entry --name="PaxHeaders/x" --type='x' --content=(pax-record "mtime" "1.5") + (pax-record "path" long))
      + (entry --name="truncated" --type='0' --content="foo")
      + (entry --name="next" --type='0' --content="bar")
  expect-equals [long, "next"] (read-names bytes)

  with-tmp-directory: | dir |
    tar.extract --reader=(io.Reader bytes) --directory=dir
    expect-equals "foo" (file.read-contents "$dir/$long").to-string
    expect-equals "bar" (file.read-contents "$dir/next").to-string
    expect-not (file.is-file "$dir/pax_global_header")

test-non-ascii-long-name:
  // The byte at position 100 is in the middle of a character.
  name := "a" + "ø" * 60
  buffer := io.Buffer
  writer := tar.Writer buffer
  writer.add name "foo" --user-name=name
  writer.close
  (tar.Reader (io.Reader buffer.bytes)).do: | header/tar.Header _ |
    expect-equals name header.name
    expect-equals ("a" + "ø" * 15) header.user-name

test-dots-in-name:
  bytes := (entry --name="a..b" --type='0' --content="foo")
      + (entry --name="../evil" --type='0' --content="foo")
      + (entry --name="x/../../evil" --type='0' --content="foo")
      + (entry --name="x\\..\\..\\evil" --type='0' --content="foo")
      + (entry --name="/evil" --type='0' --content="foo")
  with-tmp-directory: | dir |
    tar.extract --reader=(io.Reader bytes) --directory="$dir/out"
    expect-equals "foo" (file.read-contents "$dir/out/a..b").to-string
    expect-not (file.is-file "$dir/evil")
    expect-not (file.is-directory "$dir/out/x")

test-truncated:
  bytes := entry --name="foo" --type='0' --content="foo"
  // The end marker is optional.
  expect-equals ["foo"] (read-names bytes)
  expect-throw io.Reader.UNEXPECTED-END-OF-READER: read-names (bytes + bytes[..100])
  expect-throw io.Reader.UNEXPECTED-END-OF-READER: read-names bytes[..600]

test-not-a-tar:
  expect-throw "INVALID_TAR": read-names (ByteArray 2048: it & 0xff)
  corrupt := entry --name="foo" --type='0' --content="foo"
  corrupt[0] = 'g'
  expect-throw "INVALID_TAR": read-names corrupt
