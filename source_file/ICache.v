//////////////////////////////////////////////////////////////////////////////////
// Module Name : ICache
// Engineer    : xjs / modified
// Date        : 2026.06.29
// Version     : 2.4 zero-hit-busy
// Description : RISC-V 2-way set associative instruction cache.
//               1. CPU side keeps the project word-address interface:
//                  cpu_addr = pc[ADDR_WIDTH-1:2].
//               2. Memory side keeps m_rd_addr[16:2], which is the IRAM word address.
//               3. Cache hit is returned in the same cycle without entering an IDLE
//                  latch cycle, so icache_busy is only asserted on miss/refill.
//               4. The output instruction PC is exported through o_ICache_inst_addr.
//               5. Only valid/LRU are reset. Tag/data arrays are not reset.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module ICache #(
  parameter ADDR_WIDTH        = `ADDR_SIZE,
  parameter DATA_WIDTH        = `INST_WIDTH,
  parameter CACHE_DEPTH       = `ICACHE_DEPTH,
  parameter LINE_WORDS        = `ICACHE_LINE_WORDS,
  parameter BYTE_OFFSET_WIDTH = $clog2(DATA_WIDTH/8),
  parameter WAY               = 2
)(
  input  wire                                      clk,
  input  wire                                      rst_n,

  input  wire                                      cpu_req,
  input  wire [ADDR_WIDTH-1:BYTE_OFFSET_WIDTH]     cpu_addr,
  output reg  [DATA_WIDTH-1:0]                     cpu_rdata,
  output reg                                       cpu_stall,
  output wire [ADDR_WIDTH-1:BYTE_OFFSET_WIDTH]     o_ICache_inst_addr,

  output reg                                       m_rd_req,
  output reg  [16:2]                               m_rd_addr,
  input  wire                                      m_rd_ready,
  input  wire                                      m_rd_vld,
  input  wire [(LINE_WORDS*DATA_WIDTH)-1:0]        m_rd_data
);

/******************************/
/* parameter define           */
/******************************/
  localparam WORD_OFFSET_WIDTH = $clog2(LINE_WORDS);
  localparam OFFSET_WIDTH      = BYTE_OFFSET_WIDTH + WORD_OFFSET_WIDTH;

  localparam SET_NUM           = CACHE_DEPTH / WAY;
  localparam INDEX_WIDTH       = $clog2(SET_NUM);
  localparam TAG_WIDTH         = ADDR_WIDTH - INDEX_WIDTH - OFFSET_WIDTH;

  localparam [2:0] IDLE        = 3'b001;
  localparam [2:0] MISS_REQ    = 3'b010;
  localparam [2:0] REFILL      = 3'b100;

/******************************/
/* reg & wire                 */
/******************************/
  reg  [2:0]                              current_state;
  reg  [2:0]                              next_state;

  reg  [TAG_WIDTH-1:0]                    tag_array   [0:WAY-1][0:SET_NUM-1];
  reg                                     valid_array [0:WAY-1][0:SET_NUM-1];
  reg  [(LINE_WORDS*DATA_WIDTH)-1:0]      data_array  [0:WAY-1][0:SET_NUM-1];
  reg                                     lru         [0:SET_NUM-1];

  reg  [TAG_WIDTH-1:0]                    miss_tag_r;
  reg  [INDEX_WIDTH-1:0]                  miss_index_r;
  reg  [WORD_OFFSET_WIDTH-1:0]            miss_word_sel_r;
  reg                                     miss_victim_way_r;
  reg  [16:2]                             miss_line_addr_r;

  wire [TAG_WIDTH-1:0]                    cpu_tag;
  wire [INDEX_WIDTH-1:0]                  cpu_index;
  wire [WORD_OFFSET_WIDTH-1:0]            cpu_word_sel;
  wire [16:2]                             cpu_line_addr;

  wire                                    hit_0;
  wire                                    hit_1;
  wire                                    cache_hit;
  wire                                    hit_way;

  wire                                    empty_0;
  wire                                    empty_1;
  wire                                    victim_way;

  wire [DATA_WIDTH-1:0]                   way_0_word_data;
  wire [DATA_WIDTH-1:0]                   way_1_word_data;
  wire [DATA_WIDTH-1:0]                   hit_word_data;
  wire [DATA_WIDTH-1:0]                   refill_word_data;

  wire [ADDR_WIDTH-1:BYTE_OFFSET_WIDTH]   inst_addr_hit;
  wire [ADDR_WIDTH-1:BYTE_OFFSET_WIDTH]   inst_addr_refill;

  integer                                 set_i;
  integer                                 way_i;

/******************************/
/* logic                      */
/******************************/
  assign cpu_tag       = cpu_addr[ADDR_WIDTH-1:OFFSET_WIDTH+INDEX_WIDTH];
  assign cpu_index     = cpu_addr[OFFSET_WIDTH+INDEX_WIDTH-1:OFFSET_WIDTH];
  assign cpu_word_sel  = cpu_addr[OFFSET_WIDTH-1:BYTE_OFFSET_WIDTH];
  assign cpu_line_addr = {cpu_addr[16:OFFSET_WIDTH], {WORD_OFFSET_WIDTH{1'b0}}};

  assign hit_0      = valid_array[0][cpu_index] && (tag_array[0][cpu_index] == cpu_tag);
  assign hit_1      = valid_array[1][cpu_index] && (tag_array[1][cpu_index] == cpu_tag);
  assign cache_hit  = hit_0 | hit_1;
  assign hit_way    = hit_1;

  assign empty_0    = !valid_array[0][cpu_index];
  assign empty_1    = !valid_array[1][cpu_index];

  assign victim_way = empty_0 ? 1'b0 :
                      empty_1 ? 1'b1 :
                                lru[cpu_index];

  assign way_0_word_data = data_array[0][cpu_index][cpu_word_sel*DATA_WIDTH +: DATA_WIDTH];
  assign way_1_word_data = data_array[1][cpu_index][cpu_word_sel*DATA_WIDTH +: DATA_WIDTH];
  assign hit_word_data   = hit_way ? way_1_word_data : way_0_word_data;

  assign refill_word_data = m_rd_data[miss_word_sel_r*DATA_WIDTH +: DATA_WIDTH];

  assign inst_addr_hit    = cpu_addr;
  assign inst_addr_refill = {miss_line_addr_r[16:2+WORD_OFFSET_WIDTH],
                             miss_word_sel_r};

  assign o_ICache_inst_addr = (current_state == REFILL) ? inst_addr_refill :
                                                         inst_addr_hit;

/******************************/
/* state machine              */
/******************************/
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      current_state <= IDLE;
    end else begin
      current_state <= next_state;
    end
  end

  always @(*) begin
    case (current_state)
      IDLE: begin
        if (cpu_req && !cache_hit) begin
          next_state = m_rd_ready ? REFILL : MISS_REQ;
        end else begin
          next_state = IDLE;
        end
      end

      MISS_REQ: begin
        next_state = m_rd_ready ? REFILL : MISS_REQ;
      end

      REFILL: begin
        next_state = m_rd_vld ? IDLE : REFILL;
      end

      default: begin
        next_state = IDLE;
      end
    endcase
  end

/******************************/
/* output logic               */
/******************************/
  always @(*) begin
    cpu_rdata = {DATA_WIDTH{1'b0}};
    cpu_stall = 1'b0;
    m_rd_req  = 1'b0;
    m_rd_addr = 15'd0;

    case (current_state)
      IDLE: begin
        if (cpu_req) begin
          if (cache_hit) begin
            cpu_rdata = hit_word_data;
            cpu_stall = 1'b0;
          end else begin
            cpu_stall = 1'b1;
            m_rd_req  = 1'b1;
            m_rd_addr = cpu_line_addr;
          end
        end
      end

      MISS_REQ: begin
        cpu_stall = 1'b1;
        m_rd_req  = 1'b1;
        m_rd_addr = miss_line_addr_r;
      end

      REFILL: begin
        if (m_rd_vld) begin
          cpu_rdata = refill_word_data;
          cpu_stall = 1'b0;
        end else begin
          cpu_stall = 1'b1;
        end
      end

      default: begin
        cpu_stall = 1'b1;
      end
    endcase
  end

/******************************/
/* miss context register      */
/******************************/
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      miss_tag_r        <= {TAG_WIDTH{1'b0}};
      miss_index_r      <= {INDEX_WIDTH{1'b0}};
      miss_word_sel_r   <= {WORD_OFFSET_WIDTH{1'b0}};
      miss_victim_way_r <= 1'b0;
      miss_line_addr_r  <= 15'd0;
    end else if ((current_state == IDLE) && cpu_req && !cache_hit) begin
      miss_tag_r        <= cpu_tag;
      miss_index_r      <= cpu_index;
      miss_word_sel_r   <= cpu_word_sel;
      miss_victim_way_r <= victim_way;
      miss_line_addr_r  <= cpu_line_addr;
    end else begin
      miss_tag_r        <= miss_tag_r;
      miss_index_r      <= miss_index_r;
      miss_word_sel_r   <= miss_word_sel_r;
      miss_victim_way_r <= miss_victim_way_r;
      miss_line_addr_r  <= miss_line_addr_r;
    end
  end

/******************************/
/* valid array                */
/******************************/
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
        for (way_i = 0; way_i < WAY; way_i = way_i + 1) begin
          valid_array[way_i][set_i] <= 1'b0;
        end
      end
    end else if ((current_state == REFILL) && m_rd_vld) begin
      valid_array[miss_victim_way_r][miss_index_r] <= 1'b1;
    end else begin
      for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
        for (way_i = 0; way_i < WAY; way_i = way_i + 1) begin
          valid_array[way_i][set_i] <= valid_array[way_i][set_i];
        end
      end
    end
  end

/******************************/
/* lru array                  */
/******************************/
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
        lru[set_i] <= 1'b0;
      end
    end else if ((current_state == IDLE) && cpu_req && cache_hit) begin
      lru[cpu_index] <= ~hit_way;
    end else if ((current_state == REFILL) && m_rd_vld) begin
      lru[miss_index_r] <= ~miss_victim_way_r;
    end else begin
      for (set_i = 0; set_i < SET_NUM; set_i = set_i + 1) begin
        lru[set_i] <= lru[set_i];
      end
    end
  end

/******************************/
/* tag and data arrays        */
/******************************/
  always @(posedge clk) begin
    if ((current_state == REFILL) && m_rd_vld) begin
      tag_array[miss_victim_way_r][miss_index_r]  <= miss_tag_r;
      data_array[miss_victim_way_r][miss_index_r] <= m_rd_data;
    end
  end

endmodule
