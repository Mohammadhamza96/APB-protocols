
`timescale 1ns/1ps

// ============================================================
// AMBA APB5
// One requester connected to two completers
//
// Slave 1: 0x00 - 0x7F
// Slave 2: 0x80 - 0xFF
//
// FSM: IDLE, SETUP, ACCESS
// Data width: 32 bits
// Reset: Active LOW
// ============================================================


// ============================================================
// APB5 SLAVE
// ============================================================

module apb5_slave #(
    parameter DW = 32,
    parameter USER_W = 4
)(
    input                  PCLK,
    input                  PRESETn,

    input                  PSEL,
    input                  PENABLE,
    input                  PWRITE,

    input  [7:0]           PADDR,
    input  [DW-1:0]        PWDATA,
    input  [DW/8-1:0]      PSTRB,
    input  [2:0]           PPROT,

    input  [USER_W-1:0]    PAUSER,
    input  [USER_W-1:0]    PWUSER,

    input                  PREADY_IN,

    output [DW-1:0]        PRDATA,
    output                 PREADY,
    output                 PSLVERR,

    output [USER_W-1:0]    PRUSER,
    output [1:0]          PBUSER,

    output [DW-1:0]        SLAVE_REG
);

    reg [DW-1:0] slave_reg;
    reg [USER_W-1:0] read_user_reg;

    wire access_phase;
    wire write_enable;

    assign access_phase = PSEL & PENABLE & PREADY_IN;

    // This example reports an error for unaligned addresses.

    assign PSLVERR = PSEL & PENABLE & PREADY_IN &
                     (PADDR[1:0] != 2'b00);

    assign PREADY = PREADY_IN;

    assign write_enable = access_phase &
                          PWRITE &
                          ~PSLVERR;

    integer i;

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin
            slave_reg <= {DW{1'b0}};
            read_user_reg <= {USER_W{1'b0}};
        end

        else if (write_enable) begin

            // Each PSTRB bit controls one byte.

            for (i = 0; i < DW/8; i = i + 1) begin
                if (PSTRB[i])
                    slave_reg[i*8 +: 8] <= PWDATA[i*8 +: 8];
            end

            read_user_reg <= PWUSER;

        end

    end

    assign PRDATA = slave_reg;

    assign PRUSER = read_user_reg;

    assign PBUSER = PSLVERR ? 2'b10 : 2'b00;

    assign SLAVE_REG = slave_reg;

endmodule



// ============================================================
// APB5 MASTER
// ============================================================

module apb5_master(

    input                  PCLK,
    input                  PRESETn,

    // Request interface

    input                  VALID,
    input                  WRITE,

    input  [7:0]           ADDR,
    input  [31:0]          WDATA,

    input  [3:0]           STRB,
    input  [2:0]           PROT,

    input  [3:0]           AUSER,
    input  [3:0]           WUSER,

    // Slave responses

    input                  READY1,
    input                  READY2,

    input                  ERR1,
    input                  ERR2,

    input  [31:0]          RDATA1,
    input  [31:0]          RDATA2,

    input  [3:0]           RUSER1,
    input  [3:0]           RUSER2,

    input  [1:0]           BUSER1,
    input  [1:0]           BUSER2,

    // APB5 outputs

    output [7:0]           PADDR,
    output [31:0]          PWDATA,

    output [3:0]           PSTRB,
    output [2:0]           PPROT,

    output [3:0]           PAUSER,
    output [3:0]           PWUSER,

    output                 PWRITE,

    output                 PSEL1,
    output                 PSEL2,

    output                 PENABLE,
    output                 PWAKEUP,

    output                 PREADY,
    output                 PSLVERR,

    // Monitoring outputs

    output                 SETUP,
    output                 IDLE,

    output [31:0]          RDATA_OUT,

    output [3:0]           PRUSER_OUT,
    output [1:0]           PBUSER_OUT

);

    // FSM states

    localparam [1:0] S_IDLE   = 2'b00;
    localparam [1:0] S_SETUP  = 2'b01;
    localparam [1:0] S_ACCESS = 2'b10;

    reg [1:0] state;
    reg [1:0] next_state;


    // Request registers

    reg [7:0]  addr_reg;
    reg [31:0] wdata_reg;

    reg [3:0] strb_reg;
    reg [2:0] prot_reg;

    reg [3:0] auser_reg;
    reg [3:0] wuser_reg;

    reg write_reg;


    // APB bus assignments

    assign PADDR  = addr_reg;
    assign PWDATA = wdata_reg;

    assign PSTRB = strb_reg;
    assign PPROT = prot_reg;

    assign PAUSER = auser_reg;
    assign PWUSER = wuser_reg;

    assign PWRITE = write_reg;


    // State outputs

    wire selected;

    assign selected = (state == S_SETUP) |
                      (state == S_ACCESS);

    assign PENABLE = (state == S_ACCESS);

    assign SETUP = (state == S_SETUP);
    assign IDLE  = (state == S_IDLE);

    assign PWAKEUP = selected;


    // Address decoder

    assign PSEL1 = selected & ~addr_reg[7];
    assign PSEL2 = selected &  addr_reg[7];


    // Response selection

    assign PREADY = (PSEL1 & READY1) |
                    (PSEL2 & READY2);

    assign PSLVERR = (PSEL1 & ERR1) |
                     (PSEL2 & ERR2);


    // Next-state logic

    always @(*) begin

        next_state = S_IDLE;

        case (state)

            S_IDLE: begin
                if (VALID)
                    next_state = S_SETUP;
                else
                    next_state = S_IDLE;
            end

            S_SETUP: begin
                next_state = S_ACCESS;
            end

            S_ACCESS: begin

                if (!PREADY)
                    next_state = S_ACCESS;

                else if (VALID)
                    next_state = S_SETUP;

                else
                    next_state = S_IDLE;

            end

            default: begin
                next_state = S_IDLE;
            end

        endcase

    end


    // Load a new request when entering SETUP.

    wire load_request;

    assign load_request = (next_state == S_SETUP);


    // State and request registers

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            state <= S_IDLE;

            addr_reg  <= 8'h00;
            wdata_reg <= 32'h00000000;

            strb_reg <= 4'b0000;
            prot_reg <= 3'b000;

            auser_reg <= 4'b0000;
            wuser_reg <= 4'b0000;

            write_reg <= 1'b0;

        end

        else begin

            state <= next_state;

            if (load_request) begin

                addr_reg  <= ADDR;
                wdata_reg <= WDATA;

                write_reg <= WRITE;

                if (WRITE)
                    strb_reg <= STRB;
                else
                    strb_reg <= 4'b0000;

                prot_reg <= PROT;

                auser_reg <= AUSER;
                wuser_reg <= WUSER;

            end

        end

    end


    // ========================================================
    // RESPONSE CAPTURE
    // ========================================================

    reg [31:0] rdata_reg;
    reg [3:0]  ruser_reg;
    reg [1:0]  buser_reg;

    wire response_done;
    wire read_done;

    assign response_done = (state == S_ACCESS) & PREADY;

    assign read_done = response_done & ~PWRITE;


    // Select response information from the active slave.

    wire [31:0] selected_rdata;
    wire [3:0] selected_ruser;
    wire [1:0] selected_buser;

    assign selected_rdata = addr_reg[7] ? RDATA2 : RDATA1;

    assign selected_ruser = addr_reg[7] ? RUSER2 : RUSER1;

    assign selected_buser = addr_reg[7] ? BUSER2 : BUSER1;


    // Capture response information when a transfer completes.

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            rdata_reg <= 32'h00000000;
            ruser_reg <= 4'b0000;
            buser_reg <= 2'b00;

        end

        else if (response_done) begin

            // PBUSER is captured for both reads and writes.

            buser_reg <= selected_buser;

            // Read data and PRUSER are captured only on reads.

            if (read_done) begin

                rdata_reg <= selected_rdata;
                ruser_reg <= selected_ruser;

            end

        end

    end


    assign RDATA_OUT = rdata_reg;

    assign PRUSER_OUT = ruser_reg;

    assign PBUSER_OUT = buser_reg;

endmodule



// ============================================================
// APB5 TOP MODULE
// One master and two slaves
// ============================================================

module apb5_top(

    input                  PCLK,
    input                  PRESETn,

    // Request interface

    input                  VALID,
    input                  WRITE,

    input  [7:0]           ADDR,
    input  [31:0]          WDATA,

    input  [3:0]           STRB,
    input  [2:0]           PROT,

    input  [3:0]           AUSER,
    input  [3:0]           WUSER,

    // Ready controls

    input                  READY1,
    input                  READY2,

    // APB5 bus outputs

    output [7:0]           PADDR,
    output [31:0]          PWDATA,

    output [3:0]           PSTRB,
    output [2:0]           PPROT,

    output [3:0]           PAUSER,
    output [3:0]           PWUSER,

    output                 PWRITE,

    output                 PSEL1,
    output                 PSEL2,

    output                 PENABLE,
    output                 PWAKEUP,

    output                 PREADY,
    output                 PSLVERR,

    // Monitoring outputs

    output                 SETUP,
    output                 IDLE,

    output [31:0]          RDATA_OUT,

    output [3:0]           PRUSER_OUT,
    output [1:0]           PBUSER_OUT,

    output [31:0]          SLAVE1_REG,
    output [31:0]          SLAVE2_REG

);

    wire [31:0] rdata1;
    wire [31:0] rdata2;

    wire [3:0] ruser1;
    wire [3:0] ruser2;

    wire [1:0] buser1;
    wire [1:0] buser2;

    wire ready1;
    wire ready2;

    wire err1;
    wire err2;


    // Master

    apb5_master u_master(

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .VALID(VALID),
        .WRITE(WRITE),

        .ADDR(ADDR),
        .WDATA(WDATA),

        .STRB(STRB),
        .PROT(PROT),

        .AUSER(AUSER),
        .WUSER(WUSER),

        .READY1(ready1),
        .READY2(ready2),

        .ERR1(err1),
        .ERR2(err2),

        .RDATA1(rdata1),
        .RDATA2(rdata2),

        .RUSER1(ruser1),
        .RUSER2(ruser2),

        .BUSER1(buser1),
        .BUSER2(buser2),

        .PADDR(PADDR),
        .PWDATA(PWDATA),

        .PSTRB(PSTRB),
        .PPROT(PPROT),

        .PAUSER(PAUSER),
        .PWUSER(PWUSER),

        .PWRITE(PWRITE),

        .PSEL1(PSEL1),
        .PSEL2(PSEL2),

        .PENABLE(PENABLE),
        .PWAKEUP(PWAKEUP),

        .PREADY(PREADY),
        .PSLVERR(PSLVERR),

        .SETUP(SETUP),
        .IDLE(IDLE),

        .RDATA_OUT(RDATA_OUT),

        .PRUSER_OUT(PRUSER_OUT),
        .PBUSER_OUT(PBUSER_OUT)

    );


    // Slave 1

    apb5_slave #(
        .DW(32),
        .USER_W(4)
    ) u_slave1(

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .PSEL(PSEL1),
        .PENABLE(PENABLE),

        .PWRITE(PWRITE),

        .PADDR(PADDR),
        .PWDATA(PWDATA),

        .PSTRB(PSTRB),
        .PPROT(PPROT),

        .PAUSER(PAUSER),
        .PWUSER(PWUSER),

        .PREADY_IN(READY1),

        .PRDATA(rdata1),
        .PREADY(ready1),
        .PSLVERR(err1),

        .PRUSER(ruser1),
        .PBUSER(buser1),

        .SLAVE_REG(SLAVE1_REG)

    );


    // Slave 2

    apb5_slave #(
        .DW(32),
        .USER_W(4)
    ) u_slave2(

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .PSEL(PSEL2),
        .PENABLE(PENABLE),

        .PWRITE(PWRITE),

        .PADDR(PADDR),
        .PWDATA(PWDATA),

        .PSTRB(PSTRB),
        .PPROT(PPROT),

        .PAUSER(PAUSER),
        .PWUSER(PWUSER),

        .PREADY_IN(READY2),

        .PRDATA(rdata2),
        .PREADY(ready2),
        .PSLVERR(err2),

        .PRUSER(ruser2),
        .PBUSER(buser2),

        .SLAVE_REG(SLAVE2_REG)

    );

endmodule
