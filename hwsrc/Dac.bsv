package Dac;

import ConfigReg::*;
import RegIf::*;
import DacRegs::*;

typedef struct {
  Bool dds;
} DacCfg;

interface DacIfc#(numeric type aw, numeric type dw, numeric type channels);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkDac#(DacCfg cfg)(DacIfc#(aw, dw, channels))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  DacRegsIfc#(aw, dw) r <- mkDacRegs;

  Integer nCh = valueOf(channels);
  Reg#(Bit#(24)) phaseR   <- mkConfigReg(0);
  Reg#(Bit#(13)) sdmAccR  <- mkConfigReg(0);
  Reg#(Bit#(1))  sdmBitR  <- mkConfigReg(0);
  Reg#(Bit#(12)) onesR    <- mkConfigReg(0);
  Reg#(Bit#(12)) lastWinR <- mkConfigReg(0);
  Reg#(Bit#(6))  winCntR  <- mkConfigReg(0);
  Reg#(Bool)     winDoneR <- mkConfigReg(False);

  Bit#(12) ddsTop = phaseR[23:12];
  Bit#(12) ddsVal = (r.dds_wave[1:0] == 2'd2) ? (phaseR[23] == 1'b1 ? 12'd4095 : 12'd0)
                  : ((r.dds_wave[1:0] == 2'd1) ? (phaseR[23] == 1'b1 ? (~ddsTop << 1) : (ddsTop << 1)) : ddsTop);
  Bit#(12) targetLvl = (cfg.dds && r.ctrl[1] == 1'b1) ? ddsVal : r.pcm_in[11:0];

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nc16 = fromInteger(nCh);
    r.arch_id_in(32'h0600_0075);
    r.cap_in({ 15'b0, pack(cfg.dds), nc16 });
    r.version_in(32'h0001_0000);
    r.sdm_out_in({ 16'b0, lastWinR, 3'b0, sdmBitR });
    r.dds_out_in(cfg.dds ? zeroExtend(ddsVal) : 0);
    r.sts_in({ 30'b0, pack(winDoneR), r.ctrl[0] });
  endrule

  rule step_dac (r.ctrl[0] == 1'b1);
    if (cfg.dds && r.ctrl[1] == 1'b1) phaseR <= phaseR + r.dds_ftw[23:0];
    Bit#(13) sum = zeroExtend(sdmAccR[11:0]) + zeroExtend(targetLvl);
    Bit#(1) outBit = sum[12];
    sdmBitR <= outBit;
    sdmAccR <= { 1'b0, sum[11:0] };
    Bit#(12) nxOnes = onesR + zeroExtend(outBit);
    if (winCntR == 6'd31) begin
      lastWinR <= nxOnes;
      onesR    <= 0;
      winCntR  <= 0;
      winDoneR <= True;
    end else begin
      onesR   <= nxOnes;
      winCntR <= winCntR + 1;
    end
  endrule

  interface regs = r.regs;
  method Bool irq = winDoneR && (r.ctrl[2] == 1'b1);
endmodule

endpackage
