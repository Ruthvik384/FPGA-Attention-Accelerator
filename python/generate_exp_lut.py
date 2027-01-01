
from pathlib import Path
import math

OUT = Path("rtl/exp_lut.v")
OUT.parent.mkdir(parents=True, exist_ok=True)

lines = [
    "module exp_lut(",
    "    input wire [7:0] index,",
    "    output reg [16:0] exp_value",
    ");",
    "always @(*) begin",
    "    case (index)"
]

for i in range(129):
    x = -i / 16.0
    value = round(math.exp(x) * 65536)
    lines.append(
        f"        8'd{i}: exp_value = 17'd{value};"
    )

lines += [
    "        default: exp_value = 17'd0;",
    "    endcase",
    "end",
    "endmodule"
]

OUT.write_text("\n".join(lines) + "\n")

print(f"Generated {OUT}")
print("LUT entries: 129")
