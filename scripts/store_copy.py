"""Read the Markdown fields used by the App Store Connect uploader."""

LIMITS = {
    "Name": 30,
    "Subtitle": 30,
    "Promotional text": 170,
    "Description": 4000,
    "Keywords": 100,
}

# Stop at the same markers the uploader has always used for multiline copy.
END_MARKERS = {
    "Promotional text": "**Description**",
    "Description": "**Keywords**",
    "Keywords": "**What's new**",
}


def listing_field(text, field):
    label = f"**{field}**"
    marker = f"{label} ({LIMITS[field]}):" if field in LIMITS else f"{label}:"
    _, found, rest = text.partition(marker)
    if not found:
        raise ValueError(f"missing {marker}")
    if field in END_MARKERS:
        end = END_MARKERS[field]
        value, found, _ = rest.partition(end)
        if not found:
            raise ValueError(f"missing {end} after {marker}")
        return value.strip()
    return rest.partition("\n")[0].strip()


def newest_release(changelog):
    sections = changelog.split("\n## ", 2)
    if len(sections) < 2:
        raise ValueError("missing a ## X.Y.Z release heading")
    version, _, body = sections[1].partition("\n")
    whats_new = "\n".join(line[2:] for line in body.split("\n") if line.startswith("- "))
    return version.strip(), whats_new
