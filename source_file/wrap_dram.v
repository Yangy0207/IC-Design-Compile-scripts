//=====================================================================
// Description: RV32I 数据 SRAM 封装层，128KB = 4 banks x 8192 x 32bit
//              每个物理 SRAM bank 的地址端口 A 为 13 bit。
//              地址映射：addr[16:15] 选择 bank，addr[14:2] 作为 bank 内 word 地址。
//=====================================================================
`timescale 1ns/1ps
`include "defines.v"

module wrap_dram(
    input                        i_Dram_clk   ,
    input                        i_Dram_rst_n ,
    input                        i_Dram_wr_en ,
    input                        i_Dram_rd_en ,
    input  wire [2           :0] i_Dram_mem_op,
    input  wire [`DRAM_ADDR-1:0] i_Dram_addr  ,
    input  wire [`XLEN-1     :0] i_Dram_wdata ,
    output reg  [`XLEN-1     :0] o_Dram_rdata
);

//=================================================================================
// 指令类型定义
//=================================================================================
localparam  SB_TYPE  = `F3_LB;
localparam  SH_TYPE  = `F3_LH;
localparam  SW_TYPE  = `F3_LW;

localparam  LB_TYPE  = `F3_LB;
localparam  LH_TYPE  = `F3_LH;
localparam  LW_TYPE  = `F3_LW;
localparam  LBU_TYPE = `F3_LBU;
localparam  LHU_TYPE = `F3_LHU;

//=================================================================================
// 128KB D-RAM bank 组织
//=================================================================================
localparam integer SRAM_BANK_NUM        = 4;
localparam integer SRAM_BANK_ADDR_WIDTH = 13;
localparam integer SRAM_BANK_DEPTH      = 8192;

wire                        ram_cs;
reg     [`XLEN_MW-1:0]      ram_we;
wire    [`XLEN_MW-1:0]      ram_wen;
wire    [1:0]               ram_bank_sel;
reg     [1:0]               ram_bank_sel_r;
wire    [SRAM_BANK_ADDR_WIDTH-1:0] ram_addr;
reg     [`XLEN-1:0]         ram_wdata;
wire    [`XLEN-1:0]         ram_rdata;
wire    [SRAM_BANK_NUM-1:0] ram_bank_cs;

wire                        RAM_CLK;
wire    [SRAM_BANK_NUM-1:0] RAM_CEN;
wire    [SRAM_BANK_NUM-1:0] RAM_WEN;
wire    [8*`XLEN_MW-1:0]    RAM_BWEN;
wire    [SRAM_BANK_ADDR_WIDTH-1:0] RAM_ADDR;
wire    [`XLEN-1:0]         RAM_WDATA;
wire    [`XLEN-1:0]         RAM_RDATA_B0;
wire    [`XLEN-1:0]         RAM_RDATA_B1;
wire    [`XLEN-1:0]         RAM_RDATA_B2;
wire    [`XLEN-1:0]         RAM_RDATA_B3;

reg     [2:0]               mem_op_r;
reg     [1:0]               addr_low_r;

// riscv-tests 启动代码会访问 0x10008008/0x1000800c 等平台/MMIO地址。
// DCache 读缺失会按 cache line 对齐读 0x10008000~0x1000801f，
// 因此这里对整个 32B MMIO 窗口做 dummy 响应：读返回0，写忽略。
wire                        is_test_mmio_addr;
reg                         is_test_mmio_addr_r;

assign is_test_mmio_addr = (i_Dram_addr >= 32'h1000_8000) &&
                           (i_Dram_addr <  32'h1000_8020);

//=================================================================================
// 地址译码
//=================================================================================
assign ram_cs       = (i_Dram_wr_en || i_Dram_rd_en) && !is_test_mmio_addr;
assign ram_bank_sel = i_Dram_addr[16:15];
assign ram_addr     = i_Dram_addr[14:2];

assign ram_bank_cs[0] = ram_cs && (ram_bank_sel == 2'd0);
assign ram_bank_cs[1] = ram_cs && (ram_bank_sel == 2'd1);
assign ram_bank_cs[2] = ram_cs && (ram_bank_sel == 2'd2);
assign ram_bank_cs[3] = ram_cs && (ram_bank_sel == 2'd3);

// SRAM 同步读返回时使用打一拍的 bank_sel 选择 Q。
always @(posedge i_Dram_clk or negedge i_Dram_rst_n) begin
    if (!i_Dram_rst_n) begin
        ram_bank_sel_r <= 2'd0;
    end else if (ram_cs) begin
        ram_bank_sel_r <= ram_bank_sel;
    end
end

assign ram_rdata = (ram_bank_sel_r == 2'd0) ? RAM_RDATA_B0 :
                   (ram_bank_sel_r == 2'd1) ? RAM_RDATA_B1 :
                   (ram_bank_sel_r == 2'd2) ? RAM_RDATA_B2 :
                                              RAM_RDATA_B3;

//=================================================================================
// 写掩码生成
//=================================================================================
always @(*) begin
    ram_we = {`XLEN_MW{1'b0}};

    if (i_Dram_wr_en && !is_test_mmio_addr) begin
        case (i_Dram_mem_op)
            SB_TYPE: ram_we = 4'b0001 << i_Dram_addr[1:0];
            SH_TYPE: ram_we = 4'b0011 << i_Dram_addr[1:0];
            SW_TYPE: ram_we = 4'b1111;
            default: ram_we = {`XLEN_MW{1'b0}};
        endcase
    end
end

//=================================================================================
// 写数据对齐
//=================================================================================
always @(*) begin
    ram_wdata = {`XLEN{1'b0}};

    if (!is_test_mmio_addr) begin
        case (i_Dram_mem_op)
            SB_TYPE: ram_wdata[i_Dram_addr[1:0]*8 +: 8]  = i_Dram_wdata[7:0];
            SH_TYPE: ram_wdata[i_Dram_addr[1:0]*8 +: 16] = i_Dram_wdata[15:0];
            SW_TYPE: ram_wdata = i_Dram_wdata;
            default: ram_wdata = {`XLEN{1'b0}};
        endcase
    end
end

//=================================================================================
// 读控制信号打拍
//=================================================================================
always @(posedge i_Dram_clk or negedge i_Dram_rst_n) begin
    if (!i_Dram_rst_n) begin
        mem_op_r            <= 3'd0;
        addr_low_r          <= 2'b00;
        is_test_mmio_addr_r <= 1'b0;
    end else begin
        mem_op_r            <= i_Dram_mem_op;
        addr_low_r          <= i_Dram_addr[1:0];
        is_test_mmio_addr_r <= is_test_mmio_addr && i_Dram_rd_en;
    end
end

//=================================================================================
// 读数据对齐与扩展
//=================================================================================
always @(*) begin
    if (is_test_mmio_addr_r) begin
        o_Dram_rdata = {`XLEN{1'b0}};
    end else begin
        case (mem_op_r)
            LB_TYPE: begin
                o_Dram_rdata = {{`XLEN-8{ram_rdata[addr_low_r*8 + 7]}},
                                  ram_rdata[addr_low_r*8 +: 8]};
            end
            LBU_TYPE: begin
                o_Dram_rdata = {{`XLEN-8{1'b0}},
                                  ram_rdata[addr_low_r*8 +: 8]};
            end
            LH_TYPE: begin
                o_Dram_rdata = {{`XLEN-16{ram_rdata[addr_low_r*8 + 15]}},
                                  ram_rdata[addr_low_r*8 +: 16]};
            end
            LHU_TYPE: begin
                o_Dram_rdata = {{`XLEN-16{1'b0}},
                                  ram_rdata[addr_low_r*8 +: 16]};
            end
            LW_TYPE: begin
                o_Dram_rdata = ram_rdata;
            end
            default: begin
                o_Dram_rdata = {`XLEN{1'b0}};
            end
        endcase
    end
end

//=================================================================================
// FPGA 仿真环境
//=================================================================================
`ifdef FPGA_SYN

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank0 (
    .clk   ( i_Dram_clk    ),
    .cs    ( ram_bank_cs[0]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B0  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank1 (
    .clk   ( i_Dram_clk    ),
    .cs    ( ram_bank_cs[1]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B1  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank2 (
    .clk   ( i_Dram_clk    ),
    .cs    ( ram_bank_cs[2]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B2  )
);

ram_bfm #(
    .DATA_WHITH ( `XLEN                 ),
    .DATA_SIZE  ( 8                     ),
    .ADDR_WHITH ( SRAM_BANK_ADDR_WIDTH  ),
    .RAM_DEPTH  ( SRAM_BANK_DEPTH       )
) u_ram_8192_32_bank3 (
    .clk   ( i_Dram_clk    ),
    .cs    ( ram_bank_cs[3]),
    .we    ( ram_we        ),
    .addr  ( ram_addr      ),
    .wdata ( ram_wdata     ),
    .rdata ( RAM_RDATA_B3  )
);

`else

//=================================================================================
// ASIC 流片环境：4 个 8192x32 SRAM bank 组成 128KB D-RAM
//=================================================================================
assign ram_wen = ~ram_we;
assign RAM_CLK = i_Dram_clk;
assign #1 RAM_CEN   = ~ram_bank_cs;
assign #1 RAM_WEN   = {SRAM_BANK_NUM{&ram_wen}};
assign #1 RAM_ADDR  = ram_addr;
assign #1 RAM_WDATA = ram_wdata;

assign #1 RAM_BWEN = {
    {8{ram_wen[3]}}, {8{ram_wen[2]}}, {8{ram_wen[1]}}, {8{ram_wen[0]}}
};

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank0 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[0]    ),
    .WEN  ( RAM_WEN[0]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B0  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank1 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[1]    ),
    .WEN  ( RAM_WEN[1]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B1  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank2 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[2]    ),
    .WEN  ( RAM_WEN[2]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B2  )
);

S55NLLGSPH_X512Y16D32_BW u_ram_8192_32_bank3 (
    .CLK  ( RAM_CLK       ),
    .CEN  ( RAM_CEN[3]    ),
    .WEN  ( RAM_WEN[3]    ),
    .BWEN ( RAM_BWEN      ),
    .A    ( RAM_ADDR      ),
    .D    ( RAM_WDATA     ),
    .Q    ( RAM_RDATA_B3  )
);

`endif


endmodule
