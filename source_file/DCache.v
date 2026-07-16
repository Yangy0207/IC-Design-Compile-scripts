//////////////////////////////////////////////////////////////////////////////////
// name        : DCache
// engineer    : xjs / ChatGPT
// date        : 2026.06.29
// version     : v1.3.0 request-latched
// description : Two-way set associative write-through data cache.
//               CPU request address, write data and write strobe are latched
//               before tag comparison.  All hit/miss/write/refill operations use
//               the latched request, which avoids silent data corruption when
//               the MEM stage is held by cache or frontend stalls.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module DCache #(
  parameter DATA_W            = `DCACHE_DATA_WIDTH,
  parameter ADDR_W            = `DCACHE_ADDR_WIDTH,
  parameter WAY               = `DCACHE_WAY,
  parameter SET_NUM           = `DCACHE_SET_NUM,
  parameter BLOCK_WORD_SIZE   = `DCACHE_BLOCK_WORD_SIZE,
  parameter OFFSET_WIDTH      = `DCACHE_OFFSET_WIDTH,
  parameter WORD_OFFEST_WIDTH = `DCACHE_WORD_OFFSET_WIDTH,
  parameter INDEX_WIDTH       = `DCACHE_INDEX_WIDTH,
  parameter TAG_WIDTH         = `DCACHE_TAG_WIDTH
)(
  input  wire                 i_DCache_clk,
  input  wire                 i_DCache_rst_n,

  input  wire                 i_DCache_cpu_req,
  input  wire [ADDR_W-1:0]    i_DCache_cpu_addr,
  output wire                 o_DCache_cpu_valid,
  output wire [DATA_W-1:0]    o_DCache_cpu_rdata,

  input  wire                 i_DCache_cpu_wr_en,
  input  wire [DATA_W-1:0]    i_DCache_cpu_wdata,
  input  wire [DATA_W/8-1:0]  i_DCache_cpu_wr_strb,

  output wire                 o_DCache_busy,

  output reg                  o_DCache_ar_valid,
  output reg                  o_DCache_r_ready,
  output reg  [ADDR_W-1:0]    o_DCache_ar_addr,
  input  wire                 i_DCache_ar_ready,
  input  wire                 i_DCache_r_valid,
  input  wire [DATA_W-1:0]    i_DCache_r_data,

  output reg                  o_DCache_aw_valid,
  output reg  [ADDR_W-1:0]    o_DCache_aw_addr,
  output reg                  o_DCache_w_valid,
  output reg  [DATA_W-1:0]    o_DCache_w_data,
  output reg  [DATA_W/8-1:0]  o_DCache_w_strb,
  output reg                  o_DCache_b_ready,
  input  wire                 i_DCache_aw_ready,
  input  wire                 i_DCache_w_ready,
  input  wire                 i_DCache_b_valid
);

/******************************/
/* parameter define           */
/******************************/
  localparam [6:0] IDLE       = 7'b0000001;
  localparam [6:0] CMP        = 7'b0000010;
  localparam [6:0] MREQ       = 7'b0000100;
  localparam [6:0] REFILL     = 7'b0001000;
  localparam [6:0] READ       = 7'b0010000;
  localparam [6:0] WRITE      = 7'b0100000;
  localparam [6:0] WRITE_WAIT = 7'b1000000;

  localparam [DATA_W-1:0] NOP_DATA = {{(DATA_W-32){1'b0}}, 32'h00000013};

/******************************/
/* reg & wire                 */
/******************************/
  reg  [6:0]                              current_state;
  reg  [6:0]                              next_state;

  reg  [ADDR_W-1:0]                       req_addr_r;
  reg                                     req_load_r;
  reg                                     req_store_r;
  reg  [DATA_W-1:0]                       req_wdata_r;
  reg  [DATA_W/8-1:0]                     req_wstrb_r;

  wire [TAG_WIDTH-1:0]                    req_tag;
  wire [INDEX_WIDTH-1:0]                  req_index;
  wire [WORD_OFFEST_WIDTH-1:0]            req_word_offset;
  wire [ADDR_W-1:0]                       req_block_addr;

  reg  [TAG_WIDTH-1:0]                    tag_array   [0:WAY-1][0:SET_NUM-1];
  reg  [DATA_W-1:0]                       data_array  [0:WAY-1][0:SET_NUM-1][0:BLOCK_WORD_SIZE-1];
  reg                                     valid_array [0:WAY-1][0:SET_NUM-1];
  reg                                     lru_array   [0:SET_NUM-1];

  wire                                    hit_0;
  wire                                    hit_1;
  wire                                    cache_hit;
  wire                                    hit_way;

  wire                                    empty_0;
  wire                                    empty_1;
  wire                                    victim_way_comb;

  wire [DATA_W-1:0]                       hit_word_0;
  wire [DATA_W-1:0]                       hit_word_1;
  wire [DATA_W-1:0]                       hit_word_data;
  wire [DATA_W-1:0]                       resp_word_0;
  wire [DATA_W-1:0]                       resp_word_1;
  wire [DATA_W-1:0]                       resp_word_data;

  reg                                     victim_way_r;
  reg  [INDEX_WIDTH-1:0]                  miss_index_r;
  reg  [TAG_WIDTH-1:0]                    miss_tag_r;
  reg  [WORD_OFFEST_WIDTH-1:0]            miss_word_offset_r;

  reg                                     resp_way_r;
  reg  [INDEX_WIDTH-1:0]                  resp_index_r;
  reg  [WORD_OFFEST_WIDTH-1:0]            resp_word_offset_r;

  reg  [2:0]                              refill_count_r;
  reg  [2:0]                              refill_count_nxt;

  wire                                    cpu_req_fire;
  wire                                    ar_fire;
  wire                                    r_fire;
  wire                                    aw_fire;
  wire                                    w_fire;
  wire                                    b_fire;

  integer                                 set_i;
  integer                                 way_i;
  integer                                 byte_i;

/******************************/
/* logic                      */
/******************************/
  assign cpu_req_fire    = (current_state == IDLE) && (i_DCache_cpu_req || i_DCache_cpu_wr_en);

  assign req_tag         = req_addr_r[ADDR_W-1:ADDR_W-TAG_WIDTH];
  assign req_index       = req_addr_r[ADDR_W-TAG_WIDTH-1:ADDR_W-TAG_WIDTH-INDEX_WIDTH];
  assign req_word_offset = req_addr_r[OFFSET_WIDTH-1:OFFSET_WIDTH-WORD_OFFEST_WIDTH];
  assign req_block_addr  = {req_addr_r[ADDR_W-1:OFFSET_WIDTH], {OFFSET_WIDTH{1'b0}}};

  assign hit_0           = valid_array[0][req_index] && (tag_array[0][req_index] == req_tag);
  assign hit_1           = valid_array[1][req_index] && (tag_array[1][req_index] == req_tag);
  assign cache_hit       = hit_0 | hit_1;
  assign hit_way         = hit_1;

  assign empty_0         = !valid_array[0][req_index];
  assign empty_1         = !valid_array[1][req_index];
  assign victim_way_comb = empty_0 ? 1'b0 :
                           empty_1 ? 1'b1 :
                                     lru_array[req_index];

  assign hit_word_0      = data_array[0][req_index][req_word_offset];
  assign hit_word_1      = data_array[1][req_index][req_word_offset];
  assign hit_word_data   = hit_way ? hit_word_1 : hit_word_0;

  assign resp_word_0     = data_array[0][resp_index_r][resp_word_offset_r];
  assign resp_word_1     = data_array[1][resp_index_r][resp_word_offset_r];
  assign resp_word_data  = resp_way_r ? resp_word_1 : resp_word_0;

  assign o_DCache_cpu_rdata = ((current_state == CMP) && req_load_r && cache_hit) ? hit_word_data  :
                               (current_state == READ)                            ? resp_word_data :
                                                                                     NOP_DATA;

  assign o_DCache_cpu_valid = ((current_state == CMP) && req_load_r && cache_hit) ||
                              (current_state == READ);

  assign o_DCache_busy      = (current_state != IDLE) &&
                              !((current_state == CMP) && req_load_r && cache_hit) &&
                              !((current_state == CMP) && req_store_r);

  assign ar_fire = o_DCache_ar_valid && i_DCache_ar_ready;
  assign r_fire  = i_DCache_r_valid  && o_DCache_r_ready;
  assign aw_fire = o_DCache_aw_valid && i_DCache_aw_ready;
  assign w_fire  = o_DCache_w_valid  && i_DCache_w_ready;
  assign b_fire  = i_DCache_b_valid  && o_DCache_b_ready;

/******************************/
/* state machine              */
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      current_state <= IDLE;
    end else begin
      current_state <= next_state;
    end
  end

  always @(*) begin
    case (current_state)
      IDLE: begin
        next_state = (i_DCache_cpu_req || i_DCache_cpu_wr_en) ? CMP : IDLE;
      end

      CMP: begin
        if (req_store_r) begin
          next_state = WRITE;
        end else if (req_load_r && cache_hit) begin
          next_state = IDLE;
        end else if (req_load_r) begin
          next_state = MREQ;
        end else begin
          next_state = IDLE;
        end
      end

      MREQ: begin
        next_state = ar_fire ? REFILL : MREQ;
      end

      REFILL: begin
        if (r_fire && (refill_count_r == (BLOCK_WORD_SIZE-1))) begin
          next_state = READ;
        end else if (r_fire) begin
          next_state = MREQ;
        end else begin
          next_state = REFILL;
        end
      end

      READ: begin
        next_state = IDLE;
      end

      WRITE: begin
        if ((!o_DCache_aw_valid || aw_fire) && (!o_DCache_w_valid || w_fire)) begin
          next_state = WRITE_WAIT;
        end else begin
          next_state = WRITE;
        end
      end

      WRITE_WAIT: begin
        next_state = b_fire ? IDLE : WRITE_WAIT;
      end

      default: begin
        next_state = IDLE;
      end
    endcase
  end

/******************************/
/* request register           */
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      req_addr_r  <= {ADDR_W{1'b0}};
      req_load_r  <= 1'b0;
      req_store_r <= 1'b0;
      req_wdata_r <= {DATA_W{1'b0}};
      req_wstrb_r <= {(DATA_W/8){1'b0}};
    end else if (cpu_req_fire) begin
      req_addr_r  <= i_DCache_cpu_addr;
      req_load_r  <= i_DCache_cpu_req;
      req_store_r <= i_DCache_cpu_wr_en;
      req_wdata_r <= i_DCache_cpu_wdata;
      req_wstrb_r <= i_DCache_cpu_wr_strb;
    end else begin
      req_addr_r  <= req_addr_r;
      req_load_r  <= req_load_r;
      req_store_r <= req_store_r;
      req_wdata_r <= req_wdata_r;
      req_wstrb_r <= req_wstrb_r;
    end
  end

/******************************/
/* miss and response register */
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      victim_way_r        <= 1'b0;
      miss_index_r        <= {INDEX_WIDTH{1'b0}};
      miss_tag_r          <= {TAG_WIDTH{1'b0}};
      miss_word_offset_r  <= {WORD_OFFEST_WIDTH{1'b0}};
      resp_way_r          <= 1'b0;
      resp_index_r        <= {INDEX_WIDTH{1'b0}};
      resp_word_offset_r  <= {WORD_OFFEST_WIDTH{1'b0}};
    end else begin
      if ((current_state == CMP) && req_load_r && !cache_hit) begin
        victim_way_r       <= victim_way_comb;
        miss_index_r       <= req_index;
        miss_tag_r         <= req_tag;
        miss_word_offset_r <= req_word_offset;
      end else begin
        victim_way_r       <= victim_way_r;
        miss_index_r       <= miss_index_r;
        miss_tag_r         <= miss_tag_r;
        miss_word_offset_r <= miss_word_offset_r;
      end

      if ((current_state == CMP) && req_load_r && cache_hit) begin
        resp_way_r         <= hit_way;
        resp_index_r       <= req_index;
        resp_word_offset_r <= req_word_offset;
      end else if ((current_state == REFILL) && r_fire && (refill_count_r == (BLOCK_WORD_SIZE-1))) begin
        resp_way_r         <= victim_way_r;
        resp_index_r       <= miss_index_r;
        resp_word_offset_r <= miss_word_offset_r;
      end else begin
        resp_way_r         <= resp_way_r;
        resp_index_r       <= resp_index_r;
        resp_word_offset_r <= resp_word_offset_r;
      end
    end
  end

/******************************/
/* refill counter             */
/******************************/
  always @(*) begin
    if ((current_state == CMP) && req_load_r && !cache_hit) begin
      refill_count_nxt = 3'd0;
    end else if ((current_state == REFILL) && r_fire) begin
      if (refill_count_r == (BLOCK_WORD_SIZE-1)) begin
        refill_count_nxt = 3'd0;
      end else begin
        refill_count_nxt = refill_count_r + 3'd1;
      end
    end else begin
      refill_count_nxt = refill_count_r;
    end
  end

  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      refill_count_r <= 3'd0;
    end else begin
      refill_count_r <= refill_count_nxt;
    end
  end

/******************************/
/* AXI read control registers */
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      o_DCache_ar_valid <= 1'b0;
      o_DCache_ar_addr  <= {ADDR_W{1'b0}};
      o_DCache_r_ready  <= 1'b0;
    end else begin
      if ((current_state == CMP) && req_load_r && !cache_hit) begin
        o_DCache_ar_valid <= 1'b1;
        o_DCache_ar_addr  <= req_block_addr;
        o_DCache_r_ready  <= 1'b1;
      end else if ((current_state == REFILL) && r_fire && (refill_count_r != (BLOCK_WORD_SIZE-1))) begin
        o_DCache_ar_valid <= 1'b1;
        o_DCache_ar_addr  <= o_DCache_ar_addr + {{(ADDR_W-3){1'b0}}, 3'd4};
        o_DCache_r_ready  <= 1'b1;
      end else begin
        if (ar_fire) begin
          o_DCache_ar_valid <= 1'b0;
        end else begin
          o_DCache_ar_valid <= o_DCache_ar_valid;
        end

        if ((current_state == REFILL) && r_fire) begin
          o_DCache_r_ready <= 1'b0;
        end else begin
          o_DCache_r_ready <= o_DCache_r_ready;
        end

        o_DCache_ar_addr <= o_DCache_ar_addr;
      end
    end
  end

/******************************/
/* AXI write control registers*/
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      o_DCache_aw_valid <= 1'b0;
      o_DCache_aw_addr  <= {ADDR_W{1'b0}};
      o_DCache_w_valid  <= 1'b0;
      o_DCache_w_data   <= {DATA_W{1'b0}};
      o_DCache_w_strb   <= {(DATA_W/8){1'b0}};
      o_DCache_b_ready  <= 1'b0;
    end else begin
      if ((current_state == CMP) && req_store_r) begin
        o_DCache_aw_valid <= 1'b1;
        o_DCache_aw_addr  <= req_addr_r;
        o_DCache_w_valid  <= 1'b1;
        o_DCache_w_data   <= req_wdata_r;
        o_DCache_w_strb   <= req_wstrb_r;
        o_DCache_b_ready  <= 1'b1;
      end else begin
        if (aw_fire) begin
          o_DCache_aw_valid <= 1'b0;
        end else begin
          o_DCache_aw_valid <= o_DCache_aw_valid;
        end

        if (w_fire) begin
          o_DCache_w_valid <= 1'b0;
        end else begin
          o_DCache_w_valid <= o_DCache_w_valid;
        end

        if (b_fire) begin
          o_DCache_b_ready <= 1'b0;
        end else begin
          o_DCache_b_ready <= o_DCache_b_ready;
        end

        o_DCache_aw_addr <= o_DCache_aw_addr;
        o_DCache_w_data  <= o_DCache_w_data;
        o_DCache_w_strb  <= o_DCache_w_strb;
      end
    end
  end

/******************************/
/* metadata arrays            */
/******************************/
  always @(posedge i_DCache_clk or negedge i_DCache_rst_n) begin
    if (!i_DCache_rst_n) begin
      for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
        lru_array[set_i] <= 1'b0;
        for (way_i = 0; way_i < WAY; way_i = way_i + 1) begin
          valid_array[way_i][set_i] <= 1'b0;
        end
      end
    end else begin
      if ((current_state == CMP) && cache_hit) begin
        lru_array[req_index] <= ~hit_way;
      end else if ((current_state == REFILL) && r_fire && (refill_count_r == (BLOCK_WORD_SIZE-1))) begin
        valid_array[victim_way_r][miss_index_r] <= 1'b1;
        tag_array[victim_way_r][miss_index_r]   <= miss_tag_r;
        lru_array[miss_index_r]                 <= ~victim_way_r;
      end else begin
        for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
          lru_array[set_i] <= lru_array[set_i];
          for (way_i = 0; way_i < WAY; way_i = way_i + 1) begin
            valid_array[way_i][set_i] <= valid_array[way_i][set_i];
          end
        end
      end
    end
  end

/******************************/
/* data array                 */
/******************************/
  always @(posedge i_DCache_clk) begin
    if ((current_state == CMP) && req_store_r && cache_hit) begin
      for (byte_i = 0; byte_i < DATA_W/8; byte_i = byte_i + 1) begin
        if (req_wstrb_r[byte_i]) begin
          data_array[hit_way][req_index][req_word_offset][byte_i*8 +: 8]
            <= req_wdata_r[byte_i*8 +: 8];
        end
      end
    end

    if ((current_state == REFILL) && r_fire) begin
      data_array[victim_way_r][miss_index_r][refill_count_r] <= i_DCache_r_data;
    end
  end

endmodule
