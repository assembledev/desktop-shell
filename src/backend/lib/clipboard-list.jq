split("\n")
| map(
    capture("^(?<entryId>[0-9]+)\\t(?<label>.*)$")
    | . as $entry
    | ([
        $entry.label
        | capture(
            "^\\[\\[ binary data (?<size>.+) (?<kind>png|jpg|jpeg|webp|bmp|gif) (?<dimensions>[0-9]+x[0-9]+) \\]\\]$"
          )
      ] | first // null) as $image
    | {
        entryId,
        label,
        kind: ($image.kind // "text"),
        dimensions: ($image.dimensions // ""),
        size: ($image.size // ""),
        image: ($image != null)
      }
  )
