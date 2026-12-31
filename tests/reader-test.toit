// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import tar
import io

main:
  test-basic-roundtrip
  test-empty-archive
  test-empty-file
  test-large-file
  test-multiple-files
  test-long-name
  test-properties
  test-size-nul-terminator
  test-long-link-target

/**
Helper that writes a tar archive to a buffer and returns the bytes.
*/
write-tar [block] -> ByteArray:
  buffer := io.Buffer
  tw := tar.Writer buffer
  block.call tw
  tw.close
  return buffer.bytes

test-basic-roundtrip:
  bytes := write-tar: |tw/tar.Writer|
    tw.add "hello.txt" "Hello, World!"

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals "hello.txt" header.name
    expect-equals 13 header.size
    expect-equals "Hello, World!" content.to-string
    expect-equals tar.TYPE-REGULAR-FILE header.type
  expect-equals 1 count

test-empty-archive:
  bytes := write-tar: |tw/tar.Writer|
    null  // Add nothing.

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
  expect-equals 0 count

test-empty-file:
  bytes := write-tar: |tw/tar.Writer|
    tw.add "empty.txt" ""

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals "empty.txt" header.name
    expect-equals 0 header.size
    expect-equals 0 content.size
  expect-equals 1 count

test-large-file:
  large-content := ByteArray 10000: 'A' + it % 50
  bytes := write-tar: |tw/tar.Writer|
    tw.add "large.bin" large-content

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals "large.bin" header.name
    expect-equals 10000 header.size
    expect-equals large-content content
  expect-equals 1 count

test-multiple-files:
  files := {
    "first.txt": "AAA",
    "second.txt": "BBBB",
    "third.txt": "",
    "fourth.txt": "CCCCCCCC",
  }

  bytes := write-tar: |tw/tar.Writer|
    files.do: |name content|
      tw.add name content

  reader := tar.Reader (io.Reader bytes)
  found := {:}
  reader.do: |header/tar.Header content/ByteArray|
    found[header.name] = content.to-string

  expect-equals files.size found.size
  files.do: |name expected-content|
    expect-equals expected-content found[name]

test-long-name:
  long-name := "a" * 200
  bytes := write-tar: |tw/tar.Writer|
    tw.add long-name "content"

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals long-name header.name
    expect-equals "content" content.to-string
  expect-equals 1 count

test-properties:
  mtime := Time.epoch + (Duration --s=1234567890)
  bytes := write-tar: |tw/tar.Writer|
    tw.add "test.txt" "content"
        --permissions=0b110_100_100
        --uid=1000
        --gid=1000
        --mtime=mtime
        --type=tar.TYPE-REGULAR-FILE
        --user-name="user"
        --group-name="group"
        --device-major=1
        --device-minor=2

  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals "test.txt" header.name
    expect-equals 0b110_100_100 header.permissions
    expect-equals 1000 header.uid
    expect-equals 1000 header.gid
    expect-equals 7 header.size
    expect-equals 1234567890 (header.mtime.ms-since-epoch / 1000)
    expect-equals tar.TYPE-REGULAR-FILE header.type
    expect-equals "user" header.user-name
    expect-equals "group" header.group-name
    expect-equals 1 header.device-major
    expect-equals 2 header.device-minor
    expect-equals "content" content.to-string
  expect-equals 1 count

test-size-nul-terminator:
  bytes := write-tar: |tw/tar.Writer|
    tw.add "file.txt" "content"

  // Verify the size field's last byte is a NUL terminator.
  // The size field is at offset 124 with length 12.
  expect-equals 0 bytes[124 + 12 - 1]

  // Roundtrip: the Reader must parse the size correctly.
  reader := tar.Reader (io.Reader bytes)
  count := 0
  reader.do: |header/tar.Header content/ByteArray|
    count++
    expect-equals "file.txt" header.name
    expect-equals 7 header.size
    expect-equals "content" content.to-string
  expect-equals 1 count

/**
GNU tar writes the target of a link as separate entry if it has more than 100 bytes.
*/
test-long-link-target:
  long-name := "x" * 150
  // The order of the two entries is not specified.
  2.repeat: | i/int |
    bytes := write-tar: |tw/tar.Writer|
      if i == 0: tw.add "././@LongLink" ("y" * 150) --type='K'
      tw.add "././@LongLink" long-name --type='L'
      if i == 1: tw.add "././@LongLink" ("y" * 150) --type='K'
      tw.add "x" "" --type=tar.TYPE-SYMBOLIC-LINK

    names := []
    (tar.Reader (io.Reader bytes)).do: |header/tar.Header _|
      names.add header.name
    expect-list-equals [long-name] names
