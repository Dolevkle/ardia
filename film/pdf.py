import sys
lines = ["Quarterly report", "This PDF was opened from the file manager."]
text = "BT /F1 34 Tf 72 640 Td (%s) Tj 0 -60 Td /F1 18 Tf (%s) Tj ET" % tuple(lines)
objects = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
           "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
           "<< /Length %d >>\nstream\n%s\nendstream" % (len(text), text), "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
data, at = b"%PDF-1.4\n", []
for n, body in enumerate(objects, 1):
    at.append(len(data)); data += ("%d 0 obj\n%s\nendobj\n" % (n, body)).encode()
start = len(data)
data += ("xref\n0 6\n0000000000 65535 f \n" + "".join("%010d 00000 n \n" % a for a in at) + "trailer << /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % start).encode()
open(sys.argv[1], "wb").write(data)
