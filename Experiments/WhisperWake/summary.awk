BEGIN { FS = "," }
NR == 1 { if ($0 != "voice,kind,snr,apple,whisper") bad = 1; next }
{
  if (NF != 5 || $1 !~ /^(Samantha|Daniel|Karen)$/ || $2 !~ /^(bare|question|siri|near)$/ ||
      $3 !~ /^(clean|6)$/ || seen[$1,$2,$3]++) bad = 1
  if ($4 !~ /^(wake|full|reject)$/ || $5 !~ /^(wake|full|reject)$/) { missing++; next }
  key = $2 " " $3
  n[key]++
  apple[key] += ($4 != "reject")
  whisper[key] += ($5 != "reject")
  if ($2 == "question") {
    af[key] += ($4 == "full")
    wf[key] += ($5 == "full")
  }
}
END {
  if (bad || NR != 25) { print "Invalid or truncated run"; exit 1 }
  print "condition: paired, Apple wakes, Whisper wakes (full questions: Apple, Whisper)"
  for (k in n) print k ":", n[k], apple[k], whisper[k], (k in af ? "(" af[k] ", " wf[k] ")" : "")
  print "Unscored pairs:", missing+0
  if (missing) exit 2
}
