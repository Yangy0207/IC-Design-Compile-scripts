//////////////////////////////////////////////////////////////////////////////////
// Module Name : icache_sram_bridge
// Engineer    : xjs / modified
// Date        : 2026.06.23
// Version     : 1.8
// Description : ICache to Instruction SRAM bridge.
//               1. ICache side address is word address [16:2].
//               2. SRAM side address is word address [16:2].
//               3. Refill reads continuous word addresses: base, base+1, base+2...
//               4. The first SRAM read is issued in the request-accept cycle to
//                  reduce ICache miss stall by one cycle.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module icache_sram_bridge #(
  parameter LINE_WORDS = `ICACHE_LINE_WORDS,
  parameter DATA_W     = `INST_WIDTH
) (
  input  wire                         clk,
  input  wire                         rst_n,

  input  wire                         m_rd_req,
  input  wire [16:2]                  m_rd_addr,
  output wire                         m_rd_ready,
  output wire                         m_rd_vld,
  output wire [LINE_WORDS*DATA_W-1:0] m_rd_data,

  output wire                         ram_rd,
  output wire [16:2]                  ram_addr,
  input  wire [DATA_W-1:0]            ram_rdata
);

/******************************/
/* parameter define           */
/******************************/
  localparam CNT_WIDTH = $clog2(LINE_WORDS + 1);
  localparam [CNT_WIDTH-1:0] LINE_WORDS_COUNT = LINE_WORDS[CNT_WIDTH-1:0];

  localparam [1:0] IDLE = 2'b01;
  localparam [1:0] READ = 2'b10;
  localparam [1:0] DONE = 2'b11;

/******************************/
/* reg & wire                 */
/******************************/
  reg [1:0] current_state;
  reg [1:0] next_state;

  reg [16:2] base_addr_r;
  reg [16:2] base_addr_nxt;

  reg [CNT_WIDTH-1:0] read_count_r;
  reg [CNT_WIDTH-1:0] read_count_nxt;

  reg [DATA_W-1:0] word_buf_0_r;
  reg [DATA_W-1:0] word_buf_0_nxt;
  reg [DATA_W-1:0] word_buf_1_r;
  reg [DATA_W-1:0] word_buf_1_nxt;
  reg [DATA_W-1:0] word_buf_2_r;
  reg [DATA_W-1:0] word_buf_2_nxt;
  reg [DATA_W-1:0] word_buf_3_r;
  reg [DATA_W-1:0] word_buf_3_nxt;

  wire [16:2] read_addr_next;

/******************************/
/* logic                      */
/******************************/
  assign m_rd_ready = (current_state == IDLE);
  assign m_rd_vld   = (current_state == DONE);

  // In IDLE, issue the first SRAM read in the same cycle as m_rd_req.
  // In READ, read_count_r is the number of words already issued.
  assign ram_rd   = ((current_state == IDLE) && m_rd_req) ||
                    ((current_state == READ) && (read_count_r < LINE_WORDS_COUNT));
  assign ram_addr = (current_state == IDLE) ? m_rd_addr : read_addr_next;

  assign read_addr_next = base_addr_r + {{(15-CNT_WIDTH){1'b0}}, read_count_r};

  generate
    if (LINE_WORDS == 4) begin : gen_line_4
      assign m_rd_data = {word_buf_3_r, word_buf_2_r, word_buf_1_r, word_buf_0_r};
    end else if (LINE_WORDS == 2) begin : gen_line_2
      assign m_rd_data = {word_buf_1_r, word_buf_0_r};
    end else begin : gen_line_default
      assign m_rd_data = {LINE_WORDS*DATA_W{1'b0}};
    end
  endgenerate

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
        next_state = m_rd_req ? READ : IDLE;
      end

      READ: begin
        next_state = (read_count_r == LINE_WORDS_COUNT) ? DONE : READ;
      end

      DONE: begin
        next_state = IDLE;
      end

      default: begin
        next_state = IDLE;
      end
    endcase
  end

/******************************/
/* base address register      */
/******************************/
  always @(*) begin
    case (current_state)
      IDLE: begin
        base_addr_nxt = m_rd_req ? m_rd_addr : base_addr_r;
      end

      default: begin
        base_addr_nxt = base_addr_r;
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      base_addr_r <= 15'd0;
    end else begin
      base_addr_r <= base_addr_nxt;
    end
  end

/******************************/
/* read counter register      */
/******************************/
  always @(*) begin
    case (current_state)
      IDLE: begin
        read_count_nxt = m_rd_req ? {{(CNT_WIDTH-1){1'b0}}, 1'b1} : {CNT_WIDTH{1'b0}};
      end

      READ: begin
        if (read_count_r < LINE_WORDS_COUNT) begin
          read_count_nxt = read_count_r + {{(CNT_WIDTH-1){1'b0}}, 1'b1};
        end else begin
          read_count_nxt = {CNT_WIDTH{1'b0}};
        end
      end

      DONE: begin
        read_count_nxt = {CNT_WIDTH{1'b0}};
      end

      default: begin
        read_count_nxt = {CNT_WIDTH{1'b0}};
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      read_count_r <= {CNT_WIDTH{1'b0}};
    end else begin
      read_count_r <= read_count_nxt;
    end
  end

/******************************/
/* line word buffer 0         */
/******************************/
  always @(*) begin
    word_buf_0_nxt = word_buf_0_r;

    case (current_state)
      READ: begin
        if (read_count_r == {{(CNT_WIDTH-1){1'b0}}, 1'b1}) begin
          word_buf_0_nxt = ram_rdata;
        end
      end

      default: begin
        word_buf_0_nxt = word_buf_0_r;
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      word_buf_0_r <= {DATA_W{1'b0}};
    end else begin
      word_buf_0_r <= word_buf_0_nxt;
    end
  end

/******************************/
/* line word buffer 1         */
/******************************/
  always @(*) begin
    word_buf_1_nxt = word_buf_1_r;

    case (current_state)
      READ: begin
        if (read_count_r == {{(CNT_WIDTH-2){1'b0}}, 2'd2}) begin
          word_buf_1_nxt = ram_rdata;
        end
      end

      default: begin
        word_buf_1_nxt = word_buf_1_r;
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      word_buf_1_r <= {DATA_W{1'b0}};
    end else begin
      word_buf_1_r <= word_buf_1_nxt;
    end
  end

/******************************/
/* line word buffer 2         */
/******************************/
  always @(*) begin
    word_buf_2_nxt = word_buf_2_r;

    case (current_state)
      READ: begin
        if (read_count_r == {{(CNT_WIDTH-2){1'b0}}, 2'd3}) begin
          word_buf_2_nxt = ram_rdata;
        end
      end

      default: begin
        word_buf_2_nxt = word_buf_2_r;
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      word_buf_2_r <= {DATA_W{1'b0}};
    end else begin
      word_buf_2_r <= word_buf_2_nxt;
    end
  end

/******************************/
/* line word buffer 3         */
/******************************/
  always @(*) begin
    word_buf_3_nxt = word_buf_3_r;

    case (current_state)
      READ: begin
        if (read_count_r == LINE_WORDS_COUNT) begin
          word_buf_3_nxt = ram_rdata;
        end
      end

      default: begin
        word_buf_3_nxt = word_buf_3_r;
      end
    endcase
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      word_buf_3_r <= {DATA_W{1'b0}};
    end else begin
      word_buf_3_r <= word_buf_3_nxt;
    end
  end

endmodule
