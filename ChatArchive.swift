import Foundation

struct ChatTurn: Codable, Equatable, Identifiable {
  let id: UUID
  let question: String
  let answer: String

  init(question: String, answer: String) {
    self.id = UUID()
    self.question = question
    self.answer = answer
  }
}

/// Supply a dedicated local directory. Only save creates storage.
struct ChatArchive {
  private let root: URL
  private let filename = "turns.json"
  private let maxBytes = 1_048_576
  private let capacity = 30
  private enum Failure: Error { case unsafePath, invalidArchive, tooLarge }

  init(root: URL) {
    self.root = root
  }

  func load() throws -> [ChatTurn] {
    guard let directory = try openRoot(create: false) else { return [] }
    defer { close(directory) }
    guard try hasArchive(in: directory) else { return [] }
    let fd = openat(directory, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw systemError() }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw systemError() }
    try checkFile(info)
    guard info.st_size <= maxBytes else { throw Failure.tooLarge }
    let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
    guard data.count == info.st_size else { throw Failure.invalidArchive }
    let turns = try JSONDecoder().decode([ChatTurn].self, from: data)
    try validate(turns)
    return turns
  }

  func save(_ turns: [ChatTurn]) throws {
    guard !turns.isEmpty else { return try clear() }
    let recent = Array(turns.suffix(capacity))
    try validate(recent)
    let data = try JSONEncoder().encode(recent)
    guard data.count <= maxBytes else { throw Failure.tooLarge }
    guard let directory = try openRoot(create: true) else { throw Failure.unsafePath }
    defer { close(directory) }
    _ = try hasArchive(in: directory)

    // Publish only a complete private file, on the same filesystem as the destination.
    let temporary = ".\(UUID().uuidString).tmp"
    let flags = O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW
    let fd = openat(directory, temporary, flags, 0o600)
    guard fd >= 0 else { throw systemError() }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      try handle.write(contentsOf: data)
      try handle.synchronize()
      try handle.close()
      guard renameat(directory, temporary, directory, filename) == 0 else { throw systemError() }
    } catch {
      unlinkat(directory, temporary, 0)
      throw error
    }
  }

  func clear() throws {
    guard let directory = try openRoot(create: false) else { return }
    defer { close(directory) }
    guard try hasArchive(in: directory) else { return }
    if unlinkat(directory, filename, 0) != 0 && errno != ENOENT { throw systemError() }
  }

  private func validate(_ turns: [ChatTurn]) throws {
    guard turns.count <= capacity,
      turns.allSatisfy({ $0.question.utf8.count <= 16_384 && $0.answer.utf8.count <= 65_536 })
    else { throw Failure.tooLarge }
  }

  private func checkFile(_ info: stat) throws {
    guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
      info.st_uid == geteuid(), info.st_mode & 0o077 == 0
    else { throw Failure.unsafePath }
  }

  private func hasArchive(in directory: Int32) throws -> Bool {
    var info = stat()
    guard fstatat(directory, filename, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
      if errno == ENOENT { return false }
      throw systemError()
    }
    try checkFile(info)
    return true
  }

  // Pin each component so a path swap cannot redirect subsequent operations.
  private func openRoot(create: Bool) throws -> Int32? {
    let path = root.path
    guard root.isFileURL, path.hasPrefix("/"), !path.utf8.contains(0) else {
      throw Failure.unsafePath
    }
    var parts = path.split(separator: "/").map(String.init)
    guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else {
      throw Failure.unsafePath
    }
    #if os(macOS)
      // Use the physical paths for macOS's system aliases without following links.
      if parts[0] == "var" || parts[0] == "tmp" { parts.insert("private", at: 0) }
    #endif
    let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    var directory = open("/", flags)
    guard directory >= 0 else { throw systemError() }
    defer { if directory >= 0 { close(directory) } }
    for part in parts {
      var next = openat(directory, part, flags)
      if next < 0 && errno == ENOENT {
        guard create else { return nil }
        if mkdirat(directory, part, 0o700) != 0 && errno != EEXIST { throw systemError() }
        next = openat(directory, part, flags)
      }
      guard next >= 0 else { throw systemError() }
      close(directory)
      directory = next
    }
    var info = stat()
    guard fstat(directory, &info) == 0 else { throw systemError() }
    guard info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw Failure.unsafePath }
    let result = directory
    directory = -1
    return result
  }

  private func systemError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
}
