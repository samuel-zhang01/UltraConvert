"""Small deterministic PDF fixtures with controllable page geometry and text."""


def write_pdf(path, labels=("Retain this distinctive sentence.",), *, boxes=None, encrypted=False):
    boxes = boxes or [""] * len(labels)
    kids = " ".join(f"{4 + 2 * i} 0 R" for i in range(len(labels)))
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Count {len(labels)} /Kids [{kids}] /MediaBox [0 0 300 175] >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    for i, (label, geometry) in enumerate(zip(labels, boxes, strict=True)):
        stream = f"BT /F1 12 Tf 24 130 Td ({label}) Tj ET\n"
        objects += [
            "<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 3 0 R >> >> "
            f"/Contents {5 + 2 * i} 0 R {geometry} >>",
            f"<< /Length {len(stream)} >>\nstream\n{stream}endstream",
        ]
    trailer = ""
    if encrypted:
        # Synthetic locked fixture. No actual password or document content.
        zeros = "00" * 32
        objects.append(f"<< /Filter /Standard /V 1 /R 2 /O <{zeros}> /U <{zeros}> /P -4 >>")
        trailer = f" /Encrypt {len(objects)} 0 R /ID [<00> <00>]"
    contents = "%PDF-1.4\n"
    offsets = ["0000000000 65535 f "]
    for i, obj in enumerate(objects, 1):
        offsets.append(f"{len(contents):010d} 00000 n ")
        contents += f"{i} 0 obj\n{obj}\nendobj\n"
    xref = len(contents)
    contents += f"xref\n0 {len(offsets)}\n" + "\n".join(offsets)
    contents += (
        f"\ntrailer\n<< /Size {len(offsets)} /Root 1 0 R{trailer} >>\nstartxref\n{xref}\n%%EOF\n"
    )
    path.write_bytes(contents.encode("ascii"))
    return path
