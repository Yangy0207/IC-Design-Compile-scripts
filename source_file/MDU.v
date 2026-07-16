//////////////////////////////////////////////////////////////////////////////////
// Module Name  : MDU
// Engineer     : xjs / ChatGPT
// Date         : 2026.06.27
// Version      : 1.2
// Description  : RISC-V M extension multi-cycle multiply and divide unit.
//                The unit uses radix-4 iterative multiplication to halve MUL
//                latency and keeps restoring division for area efficiency.
//                Simple DIV/REM operands are completed by fast paths.
//                The state machine is one-hot encoded for timing.
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps
`include "defines.v"

module MDU(
  input  wire              i_MDU_clk,
  input  wire              i_MDU_rst_n,
  input  wire              i_MDU_start,
  input  wire              i_MDU_out_stall,
  input  wire [4:0]        i_MDU_op,
  input  wire [`XLEN-1:0]  i_MDU_src1,
  input  wire [`XLEN-1:0]  i_MDU_src2,
  output wire [`XLEN-1:0]  o_MDU_result,
  output wire              o_MDU_busy,
  output wire              o_MDU_valid
);

//------------------------------------------------------------------------------
// parameter define
//------------------------------------------------------------------------------
  localparam [2:0] ST_IDLE = 3'b001;
  localparam [2:0] ST_MUL  = 3'b010;
  localparam [2:0] ST_DIV  = 3'b100;

//------------------------------------------------------------------------------
// reg & wire
//------------------------------------------------------------------------------
  reg  [2:0]               current_state;
  reg  [2:0]               next_state;

  reg  [4:0]               op_q;
  reg  [6:0]               iter_cnt;
`ifdef XLEN_IS_64
  reg                      op_word_q;
`endif

  reg  [(2*`XLEN)-1:0]     mul_product;
  reg  [(2*`XLEN)-1:0]     mul_multiplicand;
  reg  [`XLEN-1:0]         mul_multiplier;
  reg                      mul_neg;

  wire [(2*`XLEN)-1:0]     mul_addend_one;
  wire [(2*`XLEN)-1:0]     mul_addend_two;
  wire [(2*`XLEN)-1:0]     mul_addend_three;
  wire [(2*`XLEN)-1:0]     mul_addend_sel;
  wire [(2*`XLEN)-1:0]     mul_product_next;
  wire [(2*`XLEN)-1:0]     mul_abs_product;
  wire [(2*`XLEN)-1:0]     mul_neg_product;
  wire [(2*`XLEN)-1:0]     mul_final_product;
  wire                     mul_last_iter;

  reg  [`XLEN-1:0]         div_dividend_shift;
  reg  [`XLEN-1:0]         div_divisor_abs;
  reg  [`XLEN-1:0]         div_remainder;
  reg  [`XLEN-2:0]         div_quotient;
  reg                      div_quot_neg;
  reg                      div_rem_neg;

  wire                     div_next_bit;
  wire [`XLEN:0]           div_rem_shift;
  wire [`XLEN:0]           div_divisor_ext;
  wire                     div_ge;
  wire [`XLEN-1:0]         div_rem_next;
  wire [`XLEN-1:0]         div_quot_next;
  wire [`XLEN-1:0]         div_quot_final;
  wire [`XLEN-1:0]         div_rem_final;

  wire [6:0]               iter_last;

  wire                     start_op_is_word;
  wire                     start_is_mul;
  wire                     start_is_div;
  wire                     start_mul_signed_a;
  wire                     start_mul_signed_b;
  wire                     start_div_signed;
  wire                     start_div_by_zero;
  wire                     start_div_overflow;
  wire                     start_mul_zero;
  wire                     start_div_abs_a_lt_b;
  wire                     start_div_abs_a_eq_b;
  wire                     start_div_simple;
  wire                     start_div_need_iter;
  wire                     start_result_is_div;
  wire                     start_result_is_rem;
  wire                     start_fast_quot_neg;
  wire [`XLEN-1:0]         start_mul_abs_a;
  wire [`XLEN-1:0]         start_mul_abs_b;
  wire [`XLEN-1:0]         start_div_abs_a;
  wire [`XLEN-1:0]         start_div_abs_b;
  wire [`XLEN-1:0]         start_fast_quot_abs;
  wire [`XLEN-1:0]         start_fast_quot_signed;
  wire [`XLEN-1:0]         start_fast_rem;

  reg  [`XLEN-1:0]         result_r;
  reg                      valid_r;

//------------------------------------------------------------------------------
// function define
//------------------------------------------------------------------------------
  function [`XLEN-1:0] sext32;
    input [31:0] value;
    begin
`ifdef XLEN_IS_64
      sext32 = {{32{value[31]}}, value};
`else
      sext32 = value;
`endif
    end
  endfunction

  function [`XLEN-1:0] low32_zext;
    input [`XLEN-1:0] value;
    begin
`ifdef XLEN_IS_64
      low32_zext = {32'd0, value[31:0]};
`else
      low32_zext = value;
`endif
    end
  endfunction

  function active_is_zero;
    input [`XLEN-1:0] value;
    input             word_op;
    begin
`ifdef XLEN_IS_64
      active_is_zero = word_op ? (value[31:0] == 32'd0) : (value == {`XLEN{1'b0}});
`else
      active_is_zero = (value == {`XLEN{1'b0}});
`endif
    end
  endfunction

  function active_negative;
    input [`XLEN-1:0] value;
    input             word_op;
    begin
`ifdef XLEN_IS_64
      active_negative = word_op ? value[31] : value[`XLEN-1];
`else
      active_negative = value[`XLEN-1];
`endif
    end
  endfunction

  function [`XLEN-1:0] active_abs;
    input [`XLEN-1:0] value;
    input             word_op;
    input             signed_op;
    begin
      if (!signed_op) begin
`ifdef XLEN_IS_64
        active_abs = word_op ? low32_zext(value) : value;
`else
        active_abs = value;
`endif
      end else begin
`ifdef XLEN_IS_64
        if (word_op) begin
          active_abs = value[31] ? {32'd0, (~value[31:0] + 32'd1)} : {32'd0, value[31:0]};
        end else begin
          active_abs = value[`XLEN-1] ? (~value + {{`XLEN-1{1'b0}}, 1'b1}) : value;
        end
`else
        active_abs = value[`XLEN-1] ? (~value + {{`XLEN-1{1'b0}}, 1'b1}) : value;
`endif
      end
    end
  endfunction

  function active_min_int;
    input [`XLEN-1:0] value;
    input             word_op;
    begin
`ifdef XLEN_IS_64
      active_min_int = word_op ? (value[31:0] == 32'h8000_0000) :
                                 (value == {1'b1, {`XLEN-1{1'b0}}});
`else
      active_min_int = (value == {1'b1, {`XLEN-1{1'b0}}});
`endif
    end
  endfunction

  function active_neg_one;
    input [`XLEN-1:0] value;
    input             word_op;
    begin
`ifdef XLEN_IS_64
      active_neg_one = word_op ? (value[31:0] == 32'hFFFF_FFFF) :
                                 (value == {`XLEN{1'b1}});
`else
      active_neg_one = (value == {`XLEN{1'b1}});
`endif
    end
  endfunction

  function [`XLEN-1:0] format_word_result;
    input [`XLEN-1:0] value;
    input             word_op;
    begin
`ifdef XLEN_IS_64
      format_word_result = word_op ? sext32(value[31:0]) : value;
`else
      format_word_result = value;
`endif
    end
  endfunction

//------------------------------------------------------------------------------
// logic
//------------------------------------------------------------------------------
  assign o_MDU_result = result_r;
  assign o_MDU_valid  = valid_r;
  assign o_MDU_busy   = (current_state != ST_IDLE);

`ifdef XLEN_IS_64
  assign iter_last = op_word_q ? 7'd31 : 7'd63;
`else
  assign iter_last = 7'd31;
`endif

`ifdef CPU_IS_RV64M
  assign start_op_is_word = (i_MDU_op == `ALU_MULW)  ||
                            (i_MDU_op == `ALU_DIVW)  ||
                            (i_MDU_op == `ALU_DIVUW) ||
                            (i_MDU_op == `ALU_REMW)  ||
                            (i_MDU_op == `ALU_REMUW);
`else
  assign start_op_is_word = 1'b0;
`endif

  assign start_is_mul = (i_MDU_op == `ALU_MUL)    ||
                        (i_MDU_op == `ALU_MULH)   ||
                        (i_MDU_op == `ALU_MULHSU) ||
                        (i_MDU_op == `ALU_MULHU)
`ifdef CPU_IS_RV64M
                        || (i_MDU_op == `ALU_MULW)
`endif
                        ;

  assign start_is_div = (i_MDU_op == `ALU_DIV)  ||
                        (i_MDU_op == `ALU_DIVU) ||
                        (i_MDU_op == `ALU_REM)  ||
                        (i_MDU_op == `ALU_REMU)
`ifdef CPU_IS_RV64M
                        || (i_MDU_op == `ALU_DIVW)  ||
                           (i_MDU_op == `ALU_DIVUW) ||
                           (i_MDU_op == `ALU_REMW)  ||
                           (i_MDU_op == `ALU_REMUW)
`endif
                        ;

  assign start_mul_signed_a = (i_MDU_op == `ALU_MULH) || (i_MDU_op == `ALU_MULHSU);
  assign start_mul_signed_b = (i_MDU_op == `ALU_MULH);

  assign start_div_signed = (i_MDU_op == `ALU_DIV) || (i_MDU_op == `ALU_REM)
`ifdef CPU_IS_RV64M
                            || (i_MDU_op == `ALU_DIVW) || (i_MDU_op == `ALU_REMW)
`endif
                            ;

  assign start_div_by_zero  = start_is_div && active_is_zero(i_MDU_src2, start_op_is_word);
  assign start_div_overflow = start_is_div && start_div_signed &&
                              active_min_int(i_MDU_src1, start_op_is_word) &&
                              active_neg_one(i_MDU_src2, start_op_is_word);

  assign start_mul_abs_a = active_abs(i_MDU_src1, start_op_is_word, start_mul_signed_a);
  assign start_mul_abs_b = active_abs(i_MDU_src2, start_op_is_word, start_mul_signed_b);
  assign start_div_abs_a = active_abs(i_MDU_src1, start_op_is_word, start_div_signed);
  assign start_div_abs_b = active_abs(i_MDU_src2, start_op_is_word, start_div_signed);

  assign start_mul_zero       = start_is_mul &&
                                (active_is_zero(i_MDU_src1, start_op_is_word) ||
                                 active_is_zero(i_MDU_src2, start_op_is_word));
  assign start_div_abs_a_lt_b = (start_div_abs_a < start_div_abs_b);
  assign start_div_abs_a_eq_b = (start_div_abs_a == start_div_abs_b);
  assign start_div_simple     = start_is_div && !start_div_by_zero && !start_div_overflow &&
                                (start_div_abs_a_lt_b || start_div_abs_a_eq_b ||
                                 (start_div_abs_b == {{`XLEN-1{1'b0}}, 1'b1}));
  assign start_div_need_iter  = start_is_div && !start_div_by_zero && !start_div_overflow &&
                                !start_div_simple;
  assign start_result_is_div  = (i_MDU_op == `ALU_DIV) || (i_MDU_op == `ALU_DIVU)
`ifdef CPU_IS_RV64M
                                || (i_MDU_op == `ALU_DIVW) || (i_MDU_op == `ALU_DIVUW)
`endif
                                ;
  assign start_result_is_rem  = (i_MDU_op == `ALU_REM) || (i_MDU_op == `ALU_REMU)
`ifdef CPU_IS_RV64M
                                || (i_MDU_op == `ALU_REMW) || (i_MDU_op == `ALU_REMUW)
`endif
                                ;
  assign start_fast_quot_neg    = start_div_signed &&
                                  (active_negative(i_MDU_src1, start_op_is_word) ^
                                   active_negative(i_MDU_src2, start_op_is_word));
  assign start_fast_quot_abs    = start_div_abs_a_lt_b ? {`XLEN{1'b0}} :
                                  start_div_abs_a_eq_b ? {{`XLEN-1{1'b0}}, 1'b1} :
                                                        start_div_abs_a;
  assign start_fast_quot_signed = start_fast_quot_neg ?
                                  (~start_fast_quot_abs + {{`XLEN-1{1'b0}}, 1'b1}) :
                                  start_fast_quot_abs;
  assign start_fast_rem         = start_div_abs_a_lt_b ? i_MDU_src1 : {`XLEN{1'b0}};

  assign mul_addend_one   = mul_multiplicand;
  assign mul_addend_two   = mul_multiplicand << 1;
  assign mul_addend_three = mul_multiplicand + (mul_multiplicand << 1);
  assign mul_addend_sel   = (mul_multiplier[1:0] == 2'b00) ? {(2*`XLEN){1'b0}} :
                            (mul_multiplier[1:0] == 2'b01) ? mul_addend_one :
                            (mul_multiplier[1:0] == 2'b10) ? mul_addend_two :
                                                              mul_addend_three;
  assign mul_product_next  = mul_product + mul_addend_sel;
  assign mul_abs_product   = mul_product_next;
  assign mul_neg_product   = ~mul_abs_product + {{(2*`XLEN)-1{1'b0}}, 1'b1};
  assign mul_final_product = mul_neg ? mul_neg_product : mul_abs_product;
  assign mul_last_iter     = (iter_cnt >= (iter_last - 7'd1));

`ifdef XLEN_IS_64
  assign div_next_bit = op_word_q ? div_dividend_shift[31] : div_dividend_shift[`XLEN-1];
`else
  assign div_next_bit = div_dividend_shift[`XLEN-1];
`endif

  assign div_rem_shift   = {div_remainder, div_next_bit};
  assign div_divisor_ext = {1'b0, div_divisor_abs};
  assign div_ge          = (div_rem_shift >= div_divisor_ext);
  assign div_rem_next    = div_ge ? (div_rem_shift[`XLEN-1:0] - div_divisor_abs) : div_rem_shift[`XLEN-1:0];
  assign div_quot_next   = {div_quotient, div_ge};
  assign div_quot_final  = div_quot_neg ? (~div_quot_next + {{`XLEN-1{1'b0}}, 1'b1}) : div_quot_next;
  assign div_rem_final   = div_rem_neg ? (~div_rem_next + {{`XLEN-1{1'b0}}, 1'b1}) : div_rem_next;

//------------------------------------------------------------------------------
// state machine
//------------------------------------------------------------------------------
  always @(posedge i_MDU_clk or negedge i_MDU_rst_n) begin
    if (!i_MDU_rst_n) begin
      current_state <= ST_IDLE;
    end else begin
      current_state <= next_state;
    end
  end

  always @(*) begin
    case (current_state)
      ST_IDLE : begin
        if (valid_r) begin
          next_state = ST_IDLE;
        end else if (i_MDU_start && start_is_mul && !start_mul_zero) begin
          next_state = ST_MUL;
        end else if (i_MDU_start && start_div_need_iter) begin
          next_state = ST_DIV;
        end else begin
          next_state = ST_IDLE;
        end
      end
      ST_MUL  : begin
        next_state = mul_last_iter ? ST_IDLE : ST_MUL;
      end
      ST_DIV  : begin
        next_state = (iter_cnt == iter_last) ? ST_IDLE : ST_DIV;
      end
      default : begin
        next_state = ST_IDLE;
      end
    endcase
  end

  always @(posedge i_MDU_clk or negedge i_MDU_rst_n) begin
    if (!i_MDU_rst_n) begin
      op_q               <= 5'd0;
      iter_cnt           <= 7'd0;
`ifdef XLEN_IS_64
      op_word_q          <= 1'b0;
`endif
      mul_product        <= {(2*`XLEN){1'b0}};
      mul_multiplicand   <= {(2*`XLEN){1'b0}};
      mul_multiplier     <= {`XLEN{1'b0}};
      mul_neg            <= 1'b0;
      div_dividend_shift <= {`XLEN{1'b0}};
      div_divisor_abs    <= {`XLEN{1'b0}};
      div_remainder      <= {`XLEN{1'b0}};
      div_quotient       <= {(`XLEN-1){1'b0}};
      div_quot_neg       <= 1'b0;
      div_rem_neg        <= 1'b0;
      result_r           <= {`XLEN{1'b0}};
      valid_r            <= 1'b0;
    end else begin
      case (current_state)
        ST_IDLE : begin
          if (valid_r && !i_MDU_out_stall) begin
            valid_r <= 1'b0;
          end else if (i_MDU_start && !valid_r) begin
            op_q <= i_MDU_op;
`ifdef XLEN_IS_64
            op_word_q <= start_op_is_word;
`endif
            iter_cnt <= 7'd0;

            if (start_is_mul) begin
              if (start_mul_zero) begin
                result_r <= {`XLEN{1'b0}};
                valid_r  <= 1'b1;
              end else begin
                mul_product      <= {(2*`XLEN){1'b0}};
                mul_multiplicand <= {{`XLEN{1'b0}}, (start_op_is_word ? low32_zext(start_mul_abs_a) : start_mul_abs_a)};
                mul_multiplier   <= start_op_is_word ? low32_zext(start_mul_abs_b) : start_mul_abs_b;
                mul_neg          <= (start_mul_signed_a && active_negative(i_MDU_src1, start_op_is_word)) ^
                                    (start_mul_signed_b && active_negative(i_MDU_src2, start_op_is_word));
              end
            end else if (start_is_div) begin
              if (start_div_by_zero) begin
                valid_r <= 1'b1;

                if (start_result_is_div) begin
`ifdef XLEN_IS_64
                  result_r <= start_op_is_word ? sext32(32'hFFFF_FFFF) : {`XLEN{1'b1}};
`else
                  result_r <= {`XLEN{1'b1}};
`endif
                end else begin
                  result_r <= format_word_result(i_MDU_src1, start_op_is_word);
                end
              end else if (start_div_overflow) begin
                valid_r <= 1'b1;

                if (start_result_is_div) begin
`ifdef XLEN_IS_64
                  result_r <= start_op_is_word ? sext32(32'h8000_0000) : {1'b1, {`XLEN-1{1'b0}}};
`else
                  result_r <= {1'b1, {`XLEN-1{1'b0}}};
`endif
                end else begin
                  result_r <= {`XLEN{1'b0}};
                end
              end else if (start_div_simple) begin
                valid_r <= 1'b1;

                if (start_result_is_div) begin
                  result_r <= format_word_result(start_fast_quot_signed, start_op_is_word);
                end else if (start_result_is_rem) begin
                  result_r <= format_word_result(start_fast_rem, start_op_is_word);
                end else begin
                  result_r <= {`XLEN{1'b0}};
                end
              end else begin
                div_dividend_shift <= start_op_is_word ? low32_zext(start_div_abs_a) : start_div_abs_a;
                div_divisor_abs    <= start_op_is_word ? low32_zext(start_div_abs_b) : start_div_abs_b;
                div_remainder      <= {`XLEN{1'b0}};
                div_quotient       <= {(`XLEN-1){1'b0}};
                div_quot_neg       <= start_div_signed &&
                                      (active_negative(i_MDU_src1, start_op_is_word) ^
                                       active_negative(i_MDU_src2, start_op_is_word));
                div_rem_neg        <= start_div_signed && active_negative(i_MDU_src1, start_op_is_word);
              end
            end else begin
              valid_r <= valid_r;
            end
          end else begin
            valid_r <= valid_r;
          end
        end

        ST_MUL : begin
          mul_product      <= mul_product_next;
          mul_multiplicand <= mul_multiplicand << 2;
          mul_multiplier   <= mul_multiplier >> 2;

          if (mul_last_iter) begin
            valid_r <= 1'b1;

            case (op_q)
              `ALU_MUL    : result_r <= mul_final_product[`XLEN-1:0];
              `ALU_MULH   : result_r <= mul_final_product[(2*`XLEN)-1:`XLEN];
              `ALU_MULHSU : result_r <= mul_final_product[(2*`XLEN)-1:`XLEN];
              `ALU_MULHU  : result_r <= mul_final_product[(2*`XLEN)-1:`XLEN];
`ifdef CPU_IS_RV64M
              `ALU_MULW   : result_r <= sext32(mul_final_product[31:0]);
`endif
              default     : result_r <= {`XLEN{1'b0}};
            endcase
          end else begin
            iter_cnt <= iter_cnt + 7'd2;
          end
        end

        ST_DIV : begin
          div_remainder <= div_rem_next;
          div_quotient  <= div_quot_next[`XLEN-2:0];
`ifdef XLEN_IS_64
          div_dividend_shift <= op_word_q ? {32'd0, div_dividend_shift[30:0], 1'b0} :
                                           {div_dividend_shift[`XLEN-2:0], 1'b0};
`else
          div_dividend_shift <= {div_dividend_shift[`XLEN-2:0], 1'b0};
`endif

          if (iter_cnt == iter_last) begin
            valid_r <= 1'b1;

            case (op_q)
              `ALU_DIV  : result_r <= format_word_result(div_quot_final, 1'b0);
              `ALU_DIVU : result_r <= format_word_result(div_quot_next, 1'b0);
              `ALU_REM  : result_r <= format_word_result(div_rem_final, 1'b0);
              `ALU_REMU : result_r <= format_word_result(div_rem_next, 1'b0);
`ifdef CPU_IS_RV64M
              `ALU_DIVW  : result_r <= sext32(div_quot_final[31:0]);
              `ALU_DIVUW : result_r <= sext32(div_quot_next[31:0]);
              `ALU_REMW  : result_r <= sext32(div_rem_final[31:0]);
              `ALU_REMUW : result_r <= sext32(div_rem_next[31:0]);
`endif
              default    : result_r <= {`XLEN{1'b0}};
            endcase
          end else begin
            iter_cnt <= iter_cnt + 7'd1;
          end
        end

        default : begin
          valid_r <= valid_r;
        end
      endcase
    end
  end

endmodule
