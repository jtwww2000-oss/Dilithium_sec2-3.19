`timescale 1ns / 1ps

module Dilithium_Top (
    input  wire          clk,
    input  wire          rst_n,
    input  wire          start,
    input  wire [255:0]  seed,
    input  wire [255:0]  message,
    
    output reg           done,
    output reg           verify_success
);

    (* ram_style = "block" *) reg [31:0] sk_ram  [0:1023]; 

    integer i;
    initial begin
        for (i = 0; i < 1024; i = i + 1) sk_ram[i] = 32'd0;
    end

    localparam S_IDLE       = 3'd0;
    localparam S_KEYGEN_RUN = 3'd1;
    localparam S_SIGN_RUN   = 3'd2;
    localparam S_VERIFY_RUN = 3'd3;
    localparam S_DONE       = 3'd4;

    reg [2:0] state;
    
    reg         kg_start;    wire        kg_done;
    wire        kg_pk_valid; wire [8:0]  kg_pk_addr; wire [31:0] kg_pk_data;
    wire        kg_sk_valid; wire [9:0]  kg_sk_addr; wire [31:0] kg_sk_data;

    reg         sign_start;  wire        sign_done;
    wire [9:0]  sign_sk_addr;reg  [31:0] sign_sk_data;
    wire        sign_sig_valid; wire [9:0] sign_sig_addr; wire [31:0] sign_sig_data;

    reg         ver_start;   wire        ver_done;   wire        ver_success;

    // ★ 物理隔绝：仅在 KeyGen 态允许写 SK
    always @(posedge clk) begin
        if ((kg_sk_valid === 1'b1) && (state == S_KEYGEN_RUN)) 
            sk_ram[kg_sk_addr] <= kg_sk_data;
    end

    always @(posedge clk) begin
        sign_sk_data <= sk_ram[sign_sk_addr];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done <= 0; verify_success <= 0;
            kg_start <= 0; sign_start <= 0; ver_start <= 0;
        end else begin
            kg_start <= 0; sign_start <= 0; ver_start <= 0;
            case (state)
                S_IDLE: begin
                    done <= 0; verify_success <= 0;
                    if (start) begin kg_start <= 1; state <= S_KEYGEN_RUN; end
                end
                S_KEYGEN_RUN: begin
                    if (kg_done) begin sign_start <= 1; state <= S_SIGN_RUN; end
                end
                S_SIGN_RUN: begin
                    if (sign_done) begin ver_start <= 1; state <= S_VERIFY_RUN; end
                end
                S_VERIFY_RUN: begin
                    if (ver_done) begin
                        verify_success <= ver_success;
                        done <= 1; state <= S_DONE;
                    end
                end
                S_DONE: begin
                    if (!start) state <= S_IDLE;
                end
            endcase
        end
    end

    KeyGen u_keygen (
        .clk(clk), .rst_n(rst_n), .start(kg_start), .seed(seed), .done(kg_done), .busy(), 
        .pk_valid(kg_pk_valid), .pk_addr(kg_pk_addr), .pk(kg_pk_data),
        .sk_valid(kg_sk_valid), .sk_addr(kg_sk_addr), .sk(kg_sk_data)
    );

    dilithium_sign_core u_sign (
        .clk(clk), .rst_n(rst_n), .start(sign_start), .M(message),
        .sk_addr(sign_sk_addr), .sk(sign_sk_data), .done(sign_done),
        .sig_valid(sign_sig_valid), .sig_addr(sign_sig_addr), .sig_data(sign_sig_data)
    );

    // ★ 传入严格的状态使能锁
    dilithium_verify_wrapper u_verify_wrapper (
        .clk              (clk), 
        .rst_n            (rst_n),
        .i_start          (ver_start), 
        .i_M              (message),
        
        // 传递使能锁
        .i_pk_en          (state == S_KEYGEN_RUN),
        .i_sig_en         (state == S_SIGN_RUN),
        
        .i_pk_valid       (kg_pk_valid), 
        .i_pk_addr        (kg_pk_addr), 
        .i_pk_data        (kg_pk_data),
        
        .i_sig_valid      (sign_sig_valid), 
        .i_sig_addr       (sign_sig_addr), 
        .i_sig_data       (sign_sig_data),
        
        .o_done           (ver_done), 
        .o_verify_success (ver_success)
    );
endmodule