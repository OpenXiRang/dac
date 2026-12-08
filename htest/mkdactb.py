"""DAC behavioral testbench: Sigma-Delta pulse density tracking 75% duty cycle and optional DDS."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
ch = int(k.get("channels", 2))
dds = bool(k.get("dds", True))

(out / f"Dac{label}Tb.bsv").write_text(f'''package Dac{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Dac::*;

(* synthesize *)
module mkDac{label}Tb(Empty);
  DacIfc#(8, 32, {ch}) dut <- mkDac(DacCfg {{ dds: {str(dds).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'd3072, wstrb: 4'hF }}); // 75% FS
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h5, wstrb: 4'hF }}); // enable + irq_en
      end
      40: begin
        let sd <- dut.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
        let density = sd.rdata[15:4];
        if (!irqObs || density < 20 || density > 28) begin
          $display("FAIL dac density=%0d irq=%b", density, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 42) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS DacTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
