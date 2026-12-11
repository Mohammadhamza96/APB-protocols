
`timescale 1ns/1ps

// ============================================================
// AMBA APB3
// One master connected to two slaves
//
// Address map:
// 00 - 7F : Slave 1
// 80 - FF : Slave 2
//
// FSM:
// IDLE   = 00
// SETUP  = 01
// ACCESS = 10
//
// APB3 features:
// PREADY  - Wait state support
// PSLVERR - Error response
// ============================================================


// ------------------------------------------------------------
// SLAVE MODULE
// Each slave contains one 32-bit register.
// ------------------------------------------------------------

module apb_slave #(parameter DW = 32) (

    input PCLK,
    input PRESETn,

    input PSEL,
    input PENABLE,
    input PWRITE,

    input [DW-1:0] PWDATA,

    input READY,
    input ERROR,

    output [DW-1:0] PRDATA,
    output PREADY,
    output PSLVERR

);

    reg [DW-1:0] slave_reg;

    // Slave response signals
    assign PREADY  = READY;
    assign PSLVERR = ERROR;

    // Write only when the transfer completes successfully
    wire write_enable;

    assign write_enable =
        PSEL & PENABLE & PWRITE & PREADY & ~PSLVERR;

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn)
            slave_reg <= {DW{1'b0}};

        else if (write_enable)
            slave_reg <= PWDATA;

    end

    // Read data from the register
    assign PRDATA = slave_reg;

endmodule



// ------------------------------------------------------------
// MASTER MODULE
// Controls the APB3 transfer using an FSM.
// ------------------------------------------------------------

module apb_master (

    input PCLK,
    input PRESETn,

    // External request interface
    input VALID,
    input WRITE,
    input [7:0] ADDR,
    input [31:0] WDATA,

    // Responses from both slaves
    input READY1,
    input READY2,

    input ERROR1,
    input ERROR2,

    input [31:0] RDATA1,
    input [31:0] RDATA2,

    // APB bus signals
    output [7:0] PADDR,
    output [31:0] PWDATA,
    output PWRITE,

    output PSEL1,
    output PSEL2,
    output PENABLE,

    output PREADY,
    output PSLVERR,

    // Additional status signals
    output SETUP,
    output IDLE,

    output [31:0] RDATA_OUT,
    output PSLVERR_OUT

);

    // FSM states
    localparam [1:0] S_IDLE   = 2'b00;
    localparam [1:0] S_SETUP  = 2'b01;
    localparam [1:0] S_ACCESS = 2'b10;

    reg [1:0] state;
    reg [1:0] next_state;

    // Registers for holding the current request
    reg [7:0] addr_reg;
    reg [31:0] wdata_reg;
    reg write_reg;

    assign PADDR  = addr_reg;
    assign PWDATA = wdata_reg;
    assign PWRITE = write_reg;

    // Bus control signals
    assign PENABLE = (state == S_ACCESS);
    assign SETUP   = (state == S_SETUP);
    assign IDLE    = (state == S_IDLE);

    // Address decoder
    wire selected;

    assign selected = (state == S_SETUP) ||
                      (state == S_ACCESS);

    assign PSEL1 = selected & ~addr_reg[7];
    assign PSEL2 = selected &  addr_reg[7];

    // Select the response from the active slave
    wire selected_ready;
    wire selected_error;

    assign selected_ready =
        (PSEL1 & READY1) |
        (PSEL2 & READY2);

    assign selected_error =
        (PSEL1 & ERROR1) |
        (PSEL2 & ERROR2);

    // PREADY is checked only during ACCESS
    assign PREADY = PENABLE & selected_ready;

    // PSLVERR is meaningful when ACCESS completes
    assign PSLVERR = PENABLE & PREADY & selected_error;


    // --------------------------------------------------------
    // FSM next-state logic
    // --------------------------------------------------------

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

                // SETUP always lasts one clock cycle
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


    // Load a new request when entering SETUP
    wire load_request;

    assign load_request = (next_state == S_SETUP);


    // --------------------------------------------------------
    // State and request registers
    // --------------------------------------------------------

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            state     <= S_IDLE;
            addr_reg  <= 8'h00;
            wdata_reg <= 32'h00000000;
            write_reg <= 1'b0;

        end

        else begin

            state <= next_state;

            if (load_request) begin

                addr_reg  <= ADDR;
                wdata_reg <= WDATA;
                write_reg <= WRITE;

            end

        end

    end


    // --------------------------------------------------------
    // Read-data and error-status registers
    // --------------------------------------------------------

    wire transfer_done;

    assign transfer_done = PENABLE & PREADY;

    wire [31:0] selected_rdata;

    assign selected_rdata =
        PSEL2 ? RDATA2 : RDATA1;

    reg [31:0] rdata_reg;
    reg error_reg;

    always @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            rdata_reg <= 32'h00000000;
            error_reg <= 1'b0;

        end

        else if (transfer_done) begin

            if (!PWRITE)
                rdata_reg <= selected_rdata;

            error_reg <= PSLVERR;

        end

    end

    assign RDATA_OUT  = rdata_reg;
    assign PSLVERR_OUT = error_reg;

endmodule



// ------------------------------------------------------------
// TOP MODULE
// One master and two APB3 slaves.
// ------------------------------------------------------------

module apb_top (

    input PCLK,
    input PRESETn,

    input VALID,
    input WRITE,

    input [7:0] ADDR,
    input [31:0] WDATA,

    // Slave response controls for simulation
    input READY1,
    input READY2,

    input ERROR1,
    input ERROR2,

    // APB bus outputs
    output [7:0] PADDR,
    output [31:0] PWDATA,

    output PWRITE,

    output PSEL1,
    output PSEL2,

    output PENABLE,

    output PREADY,
    output PSLVERR,

    // Status outputs
    output SETUP,
    output IDLE,

    output [31:0] RDATA_OUT,
    output PSLVERR_OUT,

    output [31:0] SLAVE1_REG,
    output [31:0] SLAVE2_REG

);

    wire [31:0] rdata1;
    wire [31:0] rdata2;

    wire pready1;
    wire pready2;

    wire pslverr1;
    wire pslverr2;


    // --------------------------------------------------------
    // Master instance
    // --------------------------------------------------------

    apb_master u_master (

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .VALID(VALID),
        .WRITE(WRITE),

        .ADDR(ADDR),
        .WDATA(WDATA),

        .READY1(pready1),
        .READY2(pready2),

        .ERROR1(pslverr1),
        .ERROR2(pslverr2),

        .RDATA1(rdata1),
        .RDATA2(rdata2),

        .PADDR(PADDR),
        .PWDATA(PWDATA),

        .PWRITE(PWRITE),

        .PSEL1(PSEL1),
        .PSEL2(PSEL2),

        .PENABLE(PENABLE),

        .PREADY(PREADY),
        .PSLVERR(PSLVERR),

        .SETUP(SETUP),
        .IDLE(IDLE),

        .RDATA_OUT(RDATA_OUT),
        .PSLVERR_OUT(PSLVERR_OUT)

    );


    // --------------------------------------------------------
    // Slave 1
    // --------------------------------------------------------

    apb_slave #(.DW(32)) u_slave1 (

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .PSEL(PSEL1),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),

        .PWDATA(PWDATA),

        .READY(READY1),
        .ERROR(ERROR1),

        .PRDATA(rdata1),

        .PREADY(pready1),
        .PSLVERR(pslverr1)

    );


    // --------------------------------------------------------
    // Slave 2
    // --------------------------------------------------------

    apb_slave #(.DW(32)) u_slave2 (

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .PSEL(PSEL2),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),

        .PWDATA(PWDATA),

        .READY(READY2),
        .ERROR(ERROR2),

        .PRDATA(rdata2),

        .PREADY(pready2),
        .PSLVERR(pslverr2)

    );


    // Display both slave registers
    assign SLAVE1_REG = rdata1;
    assign SLAVE2_REG = rdata2;

endmodule
