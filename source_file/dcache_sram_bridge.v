//////////////////////////////////////////////////////////////////////////////////
// name        : dcache_sram_bridge
// engineer    : xjs / ChatGPT
// date        : 2026.06.29
// version     : v1.3.0 write-latched
// description : Bridge between DCache AXI-like ports and wrap_dram SRAM ports.
//               The write address, write data and write strobe are latched on
//               AW/W acceptance.  SRAM write is driven from the latched payload
//               for one full cycle, which avoids address/data/strobe mismatch
//               in long mixed load/store sequences.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module dcache_sram_bridge #(
  parameter ADDR_W = `PADDR_WIDTH,
  parameter DATA_W = `XLEN,
  parameter STRB_W = `XLEN_MW
) (
  input  wire                 i_dcache_bridge_clk,
  input  wire                 i_dcache_bridge_rst_n,

  input  wire                 i_dcache_bridge_ar_valid,
  output wire                 o_dcache_bridge_ar_ready,
  input  wire [ADDR_W-1:0]    i_dcache_bridge_ar_addr,

  output reg                  o_dcache_bridge_r_valid,
  input  wire                 i_dcache_bridge_r_ready,
  output reg  [DATA_W-1:0]    o_dcache_bridge_r_data,

  input  wire                 i_dcache_bridge_aw_valid,
  output wire                 o_dcache_bridge_aw_ready,
  input  wire [ADDR_W-1:0]    i_dcache_bridge_aw_addr,

  input  wire                 i_dcache_bridge_w_valid,
  output wire                 o_dcache_bridge_w_ready,
  input  wire [DATA_W-1:0]    i_dcache_bridge_w_data,
  input  wire [STRB_W-1:0]    i_dcache_bridge_w_strb,

  output reg                  o_dcache_bridge_b_valid,
  input  wire                 i_dcache_bridge_b_ready,

  output wire                 o_dcache_bridge_dram_rd_en,
  output wire                 o_dcache_bridge_dram_wr_en,
  output reg  [2:0]           o_dcache_bridge_dram_mem_op,
  output wire [ADDR_W-1:0]    o_dcache_bridge_dram_addr,
  output reg  [DATA_W-1:0]    o_dcache_bridge_dram_wdata,
  input  wire [DATA_W-1:0]    i_dcache_bridge_dram_rdata
);

/******************************/
/* parameter define           */
/******************************/
  localparam [2:0] R_IDLE = 3'b001;
  localparam [2:0] R_WAIT = 3'b010;
  localparam [2:0] R_DATA = 3'b100;

  localparam [3:0] W_IDLE = 4'b0001;
  localparam [3:0] W_DO   = 4'b0010;
  localparam [3:0] W_RESP = 4'b0100;
  localparam [3:0] W_HOLD = 4'b1000;

/******************************/
/* reg & wire                 */
/******************************/
  reg  [2:0]          r_current_state;
  reg  [2:0]          r_next_state;

  reg  [3:0]          w_current_state;
  reg  [3:0]          w_next_state;

  reg  [ADDR_W-1:0]   r_addr_r;

  reg  [ADDR_W-1:0]   w_addr_r;
  reg  [DATA_W-1:0]   w_data_r;
  reg  [STRB_W-1:0]   w_strb_r;

  wire                ar_fire;
  wire                r_fire;
  wire                aw_w_fire;
  wire                b_fire;

`ifdef XLEN_IS_64
  wire [2:0]          w_addr_lsb;
  wire [2:0]          max_mem_op;
  wire [STRB_W-1:0]   sb_mask;
  wire [STRB_W-1:0]   sh_mask;
  wire [STRB_W-1:0]   sw_mask;
  wire [STRB_W-1:0]   sd_mask;
`else
  wire [1:0]          w_addr_lsb;
  wire [2:0]          max_mem_op;
  wire [STRB_W-1:0]   sb_mask;
  wire [STRB_W-1:0]   sh_mask;
  wire [STRB_W-1:0]   sw_mask;
`endif

/******************************/
/* logic                      */
/******************************/
  assign o_dcache_bridge_ar_ready = (r_current_state == R_IDLE);
  assign o_dcache_bridge_aw_ready = (w_current_state == W_IDLE) && i_dcache_bridge_aw_valid && i_dcache_bridge_w_valid;
  assign o_dcache_bridge_w_ready  = (w_current_state == W_IDLE) && i_dcache_bridge_aw_valid && i_dcache_bridge_w_valid;

  assign ar_fire   = i_dcache_bridge_ar_valid && o_dcache_bridge_ar_ready;
  assign r_fire    = o_dcache_bridge_r_valid  && i_dcache_bridge_r_ready;
  assign aw_w_fire = i_dcache_bridge_aw_valid && i_dcache_bridge_w_valid &&
                     o_dcache_bridge_aw_ready && o_dcache_bridge_w_ready;
  assign b_fire    = o_dcache_bridge_b_valid && i_dcache_bridge_b_ready;

  assign o_dcache_bridge_dram_rd_en = ar_fire;
  assign o_dcache_bridge_dram_wr_en = (w_current_state == W_DO);

  assign o_dcache_bridge_dram_addr  = o_dcache_bridge_dram_wr_en ? w_addr_r : i_dcache_bridge_ar_addr;

`ifdef XLEN_IS_64
  assign w_addr_lsb = w_addr_r[2:0];
  assign max_mem_op = `F3_LD;
  assign sb_mask    = 8'b0000_0001 << w_addr_lsb;
  assign sh_mask    = 8'b0000_0011 << w_addr_lsb;
  assign sw_mask    = 8'b0000_1111 << w_addr_lsb;
  assign sd_mask    = 8'b1111_1111;
`else
  assign w_addr_lsb = w_addr_r[1:0];
  assign max_mem_op = `F3_LW;
  assign sb_mask    = 4'b0001 << w_addr_lsb;
  assign sh_mask    = 4'b0011 << w_addr_lsb;
  assign sw_mask    = 4'b1111;
`endif

  always @(*) begin
    if (o_dcache_bridge_dram_wr_en) begin
      o_dcache_bridge_dram_wdata = w_data_r >> {w_addr_lsb, 3'b000};

      if (w_strb_r == sb_mask) begin
        o_dcache_bridge_dram_mem_op = `F3_SB;
      end else if (w_strb_r == sh_mask) begin
        o_dcache_bridge_dram_mem_op = `F3_SH;
      end else if (w_strb_r == sw_mask) begin
        o_dcache_bridge_dram_mem_op = `F3_SW;
`ifdef XLEN_IS_64
      end else if (w_strb_r == sd_mask) begin
        o_dcache_bridge_dram_mem_op = `F3_SD;
`endif
      end else begin
        o_dcache_bridge_dram_mem_op = max_mem_op;
      end
    end else begin
      o_dcache_bridge_dram_wdata  = {DATA_W{1'b0}};
      o_dcache_bridge_dram_mem_op = max_mem_op;
    end
  end

/******************************/
/* read state machine         */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      r_current_state <= R_IDLE;
    end else begin
      r_current_state <= r_next_state;
    end
  end

  always @(*) begin
    case (r_current_state)
      R_IDLE: begin
        r_next_state = ar_fire ? R_WAIT : R_IDLE;
      end

      R_WAIT: begin
        r_next_state = R_DATA;
      end

      R_DATA: begin
        r_next_state = r_fire ? R_IDLE : R_DATA;
      end

      default: begin
        r_next_state = R_IDLE;
      end
    endcase
  end

/******************************/
/* read address register      */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      r_addr_r <= {ADDR_W{1'b0}};
    end else if (ar_fire) begin
      r_addr_r <= i_dcache_bridge_ar_addr;
    end else begin
      r_addr_r <= r_addr_r;
    end
  end

/******************************/
/* read response register     */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      o_dcache_bridge_r_valid <= 1'b0;
      o_dcache_bridge_r_data  <= {DATA_W{1'b0}};
    end else if (r_current_state == R_WAIT) begin
      o_dcache_bridge_r_valid <= 1'b1;
      o_dcache_bridge_r_data  <= i_dcache_bridge_dram_rdata;
    end else if (r_fire) begin
      o_dcache_bridge_r_valid <= 1'b0;
      o_dcache_bridge_r_data  <= o_dcache_bridge_r_data;
    end else begin
      o_dcache_bridge_r_valid <= o_dcache_bridge_r_valid;
      o_dcache_bridge_r_data  <= o_dcache_bridge_r_data;
    end
  end

/******************************/
/* write state machine        */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      w_current_state <= W_IDLE;
    end else begin
      w_current_state <= w_next_state;
    end
  end

  always @(*) begin
    case (w_current_state)
      W_IDLE: begin
        w_next_state = aw_w_fire ? W_DO : W_IDLE;
      end

      W_DO: begin
        w_next_state = W_RESP;
      end

      W_RESP: begin
        w_next_state = b_fire ? W_IDLE : W_RESP;
      end

      W_HOLD: begin
        w_next_state = W_IDLE;
      end

      default: begin
        w_next_state = W_IDLE;
      end
    endcase
  end

/******************************/
/* write payload registers    */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      w_addr_r <= {ADDR_W{1'b0}};
      w_data_r <= {DATA_W{1'b0}};
      w_strb_r <= {STRB_W{1'b0}};
    end else if (aw_w_fire) begin
      w_addr_r <= i_dcache_bridge_aw_addr;
      w_data_r <= i_dcache_bridge_w_data;
      w_strb_r <= i_dcache_bridge_w_strb;
    end else begin
      w_addr_r <= w_addr_r;
      w_data_r <= w_data_r;
      w_strb_r <= w_strb_r;
    end
  end

/******************************/
/* write response register    */
/******************************/
  always @(posedge i_dcache_bridge_clk or negedge i_dcache_bridge_rst_n) begin
    if (!i_dcache_bridge_rst_n) begin
      o_dcache_bridge_b_valid <= 1'b0;
    end else if (w_current_state == W_DO) begin
      o_dcache_bridge_b_valid <= 1'b1;
    end else if (b_fire) begin
      o_dcache_bridge_b_valid <= 1'b0;
    end else begin
      o_dcache_bridge_b_valid <= o_dcache_bridge_b_valid;
    end
  end


endmodule
