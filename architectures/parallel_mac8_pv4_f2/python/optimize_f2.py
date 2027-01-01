from pathlib import Path
import shutil

root = Path("rtl")
backup = Path("f2_pre_opt_backup")

def replace(s, old, new):
    if s.count(old) != 1:
        raise RuntimeError(
            "Expected exactly one match: " + old[:90]
        )
    return s.replace(old, new, 1)

soft = root / "softmax_unit_f2.v"
top = root / "attention_top_f2.v"

s = soft.read_text()
t = top.read_text()

# ==========================================
# OPTIMIZATION 1: FIXED SOFTMAX LANE MUX
# ==========================================

for name in ("a", "e"):
    s = replace(
        s,
        f"assign lane_{name}[g] = "
        f"{name}[{{group_sel,2'b00}}+g];",

        f"""assign lane_{name}[g] =
            (group_sel == 2'd0) ? {name}[g] :
            (group_sel == 2'd1) ? {name}[4+g] :
            (group_sel == 2'd2) ? {name}[8+g] :
                                 {name}[12+g];"""
    )

# ==========================================
# OPTIMIZATION 2: FIXED EXPONENTIAL WRITES
# ==========================================

s = replace(
    s,
    "for(i=0;i<4;i=i+1)\n"
    "                        e[4*group_sel+i]<=lut[i];",

    "case(group_sel)\n" +
    "\n".join(
        f"    2'd{g}: for(i=0;i<4;i=i+1) "
        f"e[{4*g}+i]<=lut[i];"
        for g in range(4)
    ) +
    "\nendcase"
)

# ==========================================
# OPTIMIZATION 3: FIXED PROBABILITY WRITES
# ==========================================

s = replace(
    s,
    "for(i=0;i<4;i=i+1)\n"
    "                        "
    "probs[17*(4*group_sel+i)+:17]"
    "<=probability(prob_product[i],"
    "lane_e[i],denominator,exponent);",

    "case(group_sel)\n" +
    "\n".join(
        f"    2'd{g}: for(i=0;i<4;i=i+1)\n"
        f"        probs[{68*g}+17*i+:17]"
        f"<=probability(prob_product[i],"
        f"lane_e[i],denominator,exponent);"
        for g in range(4)
    ) +
    "\nendcase"
)

# ==========================================
# OPTIMIZATION 4: ONE-HOT SCORE ROW MUX
# ==========================================

row_mux = (
    "    wire [511:0] soft_scores;\n"
    "    assign soft_scores =\n"
    + " |\n".join(
        f"        ({{512{{row == 4'd{r}}}}} "
        f"& scaled_scores[{512*r}+:512])"
        for r in range(16)
    )
    + ";\n"
)

t = replace(
    t,
    "    wire [271:0] row_probs;",
    "    wire [271:0] row_probs;\n" + row_mux
)

t = replace(
    t,
    ".scores(scaled_scores[512*row+:512]),",
    ".scores(soft_scores),"
)

# ==========================================
# OPTIMIZATION 5: CONSTANT P ROW WRITES
# ==========================================

t = replace(
    t,
    "\n            P <= 0;\n",
    "\n"
)

t = replace(
    t,
    "\n                    P <= 0;\n",
    "\n"
)

t = replace(
    t,
    "                    P[272*row+:272] <= row_probs;\n",
    ""
)

t = replace(
    t,
    "    always @(posedge clk or negedge rst_n) begin",

    """    genvar r;

    generate
        for(r=0;r<16;r=r+1) begin: P_ROW

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)
                    P[272*r+:272] <= 0;

                else if(state == IDLE && start)
                    P[272*r+:272] <= 0;

                else if(state == SOFT_WAIT &&
                        soft_done && row == r)
                    P[272*r+:272] <= row_probs;

            end
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin"""
)

# ==========================================
# BACKUP AND SAVE OPTIMIZED RTL
# ==========================================

backup.mkdir(exist_ok=True)

for p, new in ((soft, s), (top, t)):

    b = backup / p.name

    if not b.exists():
        shutil.copy2(p, b)

    p.write_text(new)

    print("Optimized:", p)

print("=" * 50)
print("F2 RTL OPTIMIZATION COMPLETED")
print("Original files saved in f2_pre_opt_backup")
print("=" * 50)