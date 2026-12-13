import Foundation

/// Only answer self-contained calculations. Leave all other requests to the model.
func localCalculation(_ question: String) -> String? {
  guard question.utf8.count <= 512 else { return nil }
  let text = question.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  var body = text[...]
  if body.last == "." || body.last == "?" { body.removeLast() }

  func strip(_ suffix: String) -> Bool {
    guard body.hasSuffix(suffix) else { return false }
    body.removeLast(suffix.count)
    if body.last == "." || body.last == "?" { body.removeLast() }
    return true
  }

  let grading = strip(" reply only correct or incorrect")
  let digitsOnly = !grading && strip(" digits only")
  let numberOnly =
    digitsOnly
    || (!grading && (strip(" answer with just the number") || strip(" reply with the number only")))
  if !grading && !numberOnly {
    let clockOnly = strip(" reply with only its end time in hh:mm")
    if let time = clockAddition(body) { return time }
    if clockOnly { return nil }
  }

  var proposed: Decimal?
  if let claim = body.wholeMatch(
    of: #/grade the claim: (.+?) *= *(-?[0-9]{1,15}(?:\.[0-9]{1,15})?)/#)
  {
    body = claim.1
    proposed = Decimal(string: String(claim.2))
  } else if let check = body.wholeMatch(
    of: #/(?:question: )?(.+?)[?.] proposed answer: (-?[0-9]{1,15}(?:\.[0-9]{1,15})?)/#)
  {
    body = check.1
    proposed = Decimal(string: String(check.2))
  }
  guard !(grading && proposed == nil || numberOnly && proposed != nil) else { return nil }

  if let prefix = body.prefixMatch(of: #/(?:what is|what['’]s|calculate|compute) /#) {
    body = body[prefix.range.upperBound...]
  }
  // Compact dates, phone numbers and hexadecimal literals are ambiguous.
  guard body.wholeMatch(of: #/[0-9]+(?:[-/][0-9]+){2,}|[0-9]+-[0-9]{4}/#) == nil,
    !body.contains(#/\b0x/#), body.count(where: { $0 == "(" }) <= 12
  else { return nil }
  var parser = Arithmetic(rest: body)
  guard let value = parser.expression(), parser.rest.isEmpty, parser.hasOperation else {
    return nil
  }
  if let proposed { return value == proposed ? "CORRECT" : "INCORRECT" }
  let answer = NSDecimalNumber(decimal: value).stringValue
  if digitsOnly {
    guard answer.allSatisfy(\.isNumber) else { return nil }
  }
  return answer
}

private func clockAddition(_ body: Substring) -> String? {
  let clock: Substring
  let duration: Substring
  if let event = body.wholeMatch(
    of:
      #/(?:a|an|the) (?:meeting|event|class|appointment|call|movie) starts at ([0-9]{1,2}:[0-9]{2}) and lasts (.+)/#
  ) {
    (clock, duration) = (event.1, event.2)
  } else if let sum = body.wholeMatch(
    of: #/(?:what (?:time )?is |what['’]s |calculate )?([0-9]{1,2}:[0-9]{2})(?: *\+ *| plus )(.+)/#)
  {
    (clock, duration) = (sum.1, sum.2)
  } else if let after = body.wholeMatch(
    of: #/(?:what time (?:is|will it be) )?(.+) (?:after|from) ([0-9]{1,2}:[0-9]{2})/#)
  {
    (clock, duration) = (after.2, after.1)
  } else {
    return nil
  }

  guard let hour = Int(clock.dropLast(3)), hour < 24, let minute = Int(clock.suffix(2)), minute < 60
  else { return nil }
  var total = hour * 60 + minute
  var remaining = duration
  if let hours = remaining.prefixMatch(of: #/([0-9]{1,6}) (?:hours?|hrs?)\b/#),
    let count = Int(hours.1)
  {
    total += count * 60
    remaining = remaining[hours.range.upperBound...]
    if !remaining.isEmpty {
      guard let join = remaining.prefixMatch(of: #/ (?:and )?/#) else { return nil }
      remaining = remaining[join.range.upperBound...]
    }
  }
  if !remaining.isEmpty {
    guard let minutes = remaining.wholeMatch(of: #/([0-9]{1,6}) (?:minutes?|mins?)/#),
      let count = Int(minutes.1)
    else { return nil }
    total += count
  }
  return String(format: "%02d:%02d", total / 60 % 24, total % 60)
}

private struct Arithmetic {
  var rest: Substring
  var hasOperation = false

  mutating func expression() -> Decimal? {
    guard var value = product() else { return nil }
    while let op = rest.prefixMatch(of: #/ *(\+|-|−) *| (plus|minus) /#) {
      rest = rest[op.range.upperBound...]
      guard var rhs = product() else { return nil }
      var result = Decimal()
      let add = op.1 == "+" || op.2 == "plus"
      let status =
        add
        ? NSDecimalAdd(&result, &value, &rhs, .plain)
        : NSDecimalSubtract(&result, &value, &rhs, .plain)
      guard status == .noError else { return nil }
      value = result
      hasOperation = true
    }
    return value
  }

  private mutating func product() -> Decimal? {
    guard var value = atom() else { return nil }
    while let op = rest.prefixMatch(
      of: #/ *(\*|×|x|/|÷) *| (times|multiplied by|divided by) /#)
    {
      rest = rest[op.range.upperBound...]
      guard var rhs = atom() else { return nil }
      var result = Decimal()
      if op.1 == "/" || op.1 == "÷" || op.2 == "divided by" {
        // Decimal division may silently truncate a recurring quotient.
        var check = Decimal()
        guard rhs != 0, NSDecimalDivide(&result, &value, &rhs, .plain) == .noError,
          NSDecimalMultiply(&check, &result, &rhs, .plain) == .noError, check == value
        else {
          return nil
        }
      } else {
        guard NSDecimalMultiply(&result, &value, &rhs, .plain) == .noError else { return nil }
      }
      value = result
      hasOperation = true
    }
    return value
  }

  private mutating func atom() -> Decimal? {
    if let open = rest.prefixMatch(of: #/\( */#) {
      rest = rest[open.range.upperBound...]
      guard let value = expression(), let close = rest.prefixMatch(of: #/ *\)/#) else { return nil }
      rest = rest[close.range.upperBound...]
      return value
    }
    guard let number = rest.prefixMatch(of: #/-?[0-9]{1,15}(?:\.[0-9]{1,15})?/#) else { return nil }
    rest = rest[number.range.upperBound...]
    return Decimal(string: String(number.output))
  }
}
