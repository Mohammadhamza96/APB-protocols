
`timescale 1ns/1ps

// ============================================================
// Testbench for AMBA APB3
// One master connected to two slaves
//
// Tests:
// 1. Reset
// 2. Write to Slave 1
// 3. Write to Slave 2 with wait states
// 4. Read from Slave 1
// 5. Read from Slave 2
// 6. One wait state
// 7. Multiple wait states
// 8. Read error
// 9. Write error
// 10. Check that failed write does not change the register
// ============================================================

module tb;

    // Clock and reset
    reg PCLK;
    reg PRESETn;

    // Master request signals
    reg VALID;
    reg WRITE;

    reg [7:0] ADDR;
    reg [31:0] WDATA;

    // Slave response controls
    reg READY1;
    reg READY2;

    reg ERROR1;
    reg ERROR2;

    // APB bus signals
    wire [7:0] PADDR;
    wire [31:0] PWDATA;

    wire PWRITE;

    wire PSEL1;
    wire PSEL2;

    wire PENABLE;

    wire PREADY;
    wire PSLVERR;

    // Status signals
    wire SETUP;
    wire IDLE;

    wire [31:0] RDATA_OUT;
    wire PSLVERR_OUT;

    wire [31:0] SLAVE1_REG;
    wire [31:0] SLAVE2_REG;


    // --------------------------------------------------------
    // DUT
    // --------------------------------------------------------

    apb_top dut (

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .VALID(VALID),
        .WRITE(WRITE),

        .ADDR(ADDR),
        .WDATA(WDATA),

        .READY1(READY1),
        .READY2(READY2),

        .ERROR1(ERROR1),
        .ERROR2(ERROR2),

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
        .PSLVERR_OUT(PSLVERR_OUT),

        .SLAVE1_REG(SLAVE1_REG),
        .SLAVE2_REG(SLAVE2_REG)

    );


    // --------------------------------------------------------
    // Clock generation: 10 ns period
    // --------------------------------------------------------

    initial PCLK = 1'b0;

    always #5 PCLK = ~PCLK;


    // --------------------------------------------------------
    // Test checking variables
    // --------------------------------------------------------

    integer errors;
    integer checks;

    localparam NAME_BITS = 8 * 64;


    // --------------------------------------------------------
    // Check a single-bit signal
    // --------------------------------------------------------

    task check_bit;

        input [NAME_BITS-1:0] name;
        input actual;
        input expected;

        begin

            checks = checks + 1;

            if (actual !== expected) begin

                errors = errors + 1;

                $display(
                    "[%0t] FAIL: %0s is %b, expected %b",
                    $time, name, actual, expected
                );

            end

        end

    endtask


    // --------------------------------------------------------
    // Check a 32-bit signal
    // --------------------------------------------------------

    task check_word;

        input [NAME_BITS-1:0] name;
        input [31:0] actual;
        input [31:0] expected;

        begin

            checks = checks + 1;

            if (actual !== expected) begin

                errors = errors + 1;

                $display(
                    "[%0t] FAIL: %0s is 0x%08h, expected 0x%08h",
                    $time, name, actual, expected
                );

            end

        end

    endtask


    // --------------------------------------------------------
    // APB3 transfer task
    //
    // is_write    = 1 for write, 0 for read
    // addr        = address of the selected slave
    // data        = data to be written
    // wait_cycles = number of extra ACCESS cycles
    // force_error = 1 to generate a slave error
    // --------------------------------------------------------

    task do_transfer;

        input is_write;
        input [7:0] addr;
        input [31:0] data;
        input integer wait_cycles;
        input force_error;

        integer i;

        reg uses_slave2;

        reg [31:0] slave1_before;
        reg [31:0] slave2_before;

        reg [31:0] addr_word;

        begin

            uses_slave2 = addr[7];

            addr_word = {24'h000000, addr};

            slave1_before = SLAVE1_REG;
            slave2_before = SLAVE2_REG;


            // ------------------------------------------------
            // 1. Give the master a new request
            // ------------------------------------------------

            @(negedge PCLK);

            VALID = 1'b1;

            WRITE = is_write;

            ADDR = addr;

            WDATA = data;

            READY1 = 1'b1;
            READY2 = 1'b1;

            ERROR1 = 1'b0;
            ERROR2 = 1'b0;


            // Configure the selected slave
            if (uses_slave2) begin

                READY2 = (wait_cycles == 0);
                ERROR2 = force_error;

            end

            else begin

                READY1 = (wait_cycles == 0);
                ERROR1 = force_error;

            end


            check_bit(
                "Master is IDLE before request",
                IDLE, 1'b1
            );


            // ------------------------------------------------
            // 2. SETUP phase
            // ------------------------------------------------

            @(negedge PCLK);

            VALID = 1'b0;

            check_bit("Master enters SETUP", SETUP, 1'b1);

            check_bit("PENABLE is LOW in SETUP",
                      PENABLE, 1'b0);

            check_bit("Correct slave 1 selection",
                      PSEL1, ~uses_slave2);

            check_bit("Correct slave 2 selection",
                      PSEL2, uses_slave2);

            check_bit("Correct write control",
                      PWRITE, is_write);

            check_word("Address remains correct",
                       {24'h000000, PADDR}, addr_word);

            check_word("Write data remains correct",
                       PWDATA, data);


            // ------------------------------------------------
            // 3. ACCESS phase
            // ------------------------------------------------

            @(negedge PCLK);

            check_bit("PENABLE is HIGH in ACCESS",
                      PENABLE, 1'b1);

            check_bit("SETUP is LOW in ACCESS",
                      SETUP, 1'b0);


            // ------------------------------------------------
            // 4. Wait-state checking
            // ------------------------------------------------

            for (i = 0; i < wait_cycles; i = i + 1) begin

                check_bit("PREADY remains LOW",
                          PREADY, 1'b0);

                check_bit("Master remains in ACCESS",
                          PENABLE, 1'b1);

                check_bit("PSLVERR remains inactive while waiting",
                          PSLVERR, 1'b0);

                check_word("Address stays stable",
                           {24'h000000, PADDR}, addr_word);

                check_word("Write data stays stable",
                           PWDATA, data);

                check_word("Slave 1 register stays unchanged",
                           SLAVE1_REG, slave1_before);

                check_word("Slave 2 register stays unchanged",
                           SLAVE2_REG, slave2_before);

                @(negedge PCLK);

            end


            // ------------------------------------------------
            // 5. Slave becomes ready
            // ------------------------------------------------

            READY1 = 1'b1;
            READY2 = 1'b1;

            #1;

            check_bit("PREADY becomes HIGH",
                      PREADY, 1'b1);

            check_bit("Correct PSLVERR response",
                      PSLVERR, force_error);


            // ------------------------------------------------
            // 6. Transfer completion
            // ------------------------------------------------

            @(negedge PCLK);

            check_bit("Master returns to IDLE",
                      IDLE, 1'b1);

            check_bit("PENABLE becomes LOW",
                      PENABLE, 1'b0);

            check_bit("PSEL1 becomes LOW",
                      PSEL1, 1'b0);

            check_bit("PSEL2 becomes LOW",
                      PSEL2, 1'b0);

            check_bit("Error status is captured",
                      PSLVERR_OUT, force_error);


            // Remove error inputs after completion
            ERROR1 = 1'b0;
            ERROR2 = 1'b0;

        end

    endtask


    // --------------------------------------------------------
    // Main test sequence
    // --------------------------------------------------------

    initial begin

        errors = 0;
        checks = 0;


        // Waveform generation
        $dumpfile("dump.vcd");
        $dumpvars(0, tb);


        // Initial values
        PRESETn = 1'b0;

        VALID = 1'b0;
        WRITE = 1'b0;

        ADDR = 8'h00;
        WDATA = 32'h00000000;

        READY1 = 1'b1;
        READY2 = 1'b1;

        ERROR1 = 1'b0;
        ERROR2 = 1'b0;


        // ----------------------------------------------------
        // TEST 0: Reset
        // ----------------------------------------------------

        repeat (2) @(negedge PCLK);

        PRESETn = 1'b1;

        @(negedge PCLK);

        $display("\nTEST 0: Reset operation");

        check_bit("Master is IDLE after reset",
                  IDLE, 1'b1);

        check_word("Slave 1 register is cleared",
                   SLAVE1_REG, 32'h00000000);

        check_word("Slave 2 register is cleared",
                   SLAVE2_REG, 32'h00000000);


        // ----------------------------------------------------
        // TEST 1: Write to Slave 1
        // ----------------------------------------------------

        $display("\nTEST 1: Write data to Slave 1");

        do_transfer(
            1'b1,
            8'h00,
            32'hA5A5A5A5,
            0,
            1'b0
        );

        check_word("Slave 1 contains written data",
                   SLAVE1_REG, 32'hA5A5A5A5);

        check_word("Slave 2 remains unchanged",
                   SLAVE2_REG, 32'h00000000);


        // ----------------------------------------------------
        // TEST 2: Write to Slave 2 with 3 wait states
        // ----------------------------------------------------

        $display("\nTEST 2: Write to Slave 2 with 3 wait states");

        do_transfer(
            1'b1,
            8'h80,
            32'h5A5A5A5A,
            3,
            1'b0
        );

        check_word("Slave 2 contains written data",
                   SLAVE2_REG, 32'h5A5A5A5A);


        // ----------------------------------------------------
        // TEST 3: Read from Slave 1
        // ----------------------------------------------------

        $display("\nTEST 3: Read data from Slave 1");

        do_transfer(
            1'b0,
            8'h00,
            32'h00000000,
            0,
            1'b0
        );

        check_word("Correct data received from Slave 1",
                   RDATA_OUT, 32'hA5A5A5A5);


        // ----------------------------------------------------
        // TEST 4: Read from Slave 2 with 2 wait states
        // ----------------------------------------------------

        $display("\nTEST 4: Read from Slave 2 with 2 wait states");

        do_transfer(
            1'b0,
            8'h80,
            32'h00000000,
            2,
            1'b0
        );

        check_word("Correct data received from Slave 2",
                   RDATA_OUT, 32'h5A5A5A5A);


        // ----------------------------------------------------
        // TEST 5: One wait state
        // ----------------------------------------------------

        $display("\nTEST 5: Transfer with one wait state");

        do_transfer(
            1'b1,
            8'h04,
            32'h11223344,
            1,
            1'b0
        );

        check_word("Slave 1 updated after waiting",
                   SLAVE1_REG, 32'h11223344);


        // ----------------------------------------------------
        // TEST 6: Multiple wait states
        // ----------------------------------------------------

        $display("\nTEST 6: Transfer with five wait states");

        do_transfer(
            1'b1,
            8'h84,
            32'hCAFEBABE,
            5,
            1'b0
        );

        check_word("Slave 2 updated after waiting",
                   SLAVE2_REG, 32'hCAFEBABE);


        // ----------------------------------------------------
        // TEST 7: Forced read error
        // ----------------------------------------------------

        $display("\nTEST 7: Read error response");

        do_transfer(
            1'b0,
            8'h80,
            32'h00000000,
            0,
            1'b1
        );

        check_bit("Read error is recorded",
                  PSLVERR_OUT, 1'b1);


        // ----------------------------------------------------
        // TEST 8: Forced write error
        // ----------------------------------------------------

        $display("\nTEST 8: Write error response");

        do_transfer(
            1'b1,
            8'h00,
            32'hDEADBEEF,
            0,
            1'b1
        );

        check_bit("Write error is recorded",
                  PSLVERR_OUT, 1'b1);


        // ----------------------------------------------------
        // TEST 9: Failed write must not change register
        // ----------------------------------------------------

        $display("\nTEST 9: Check failed write");

        check_word("Slave 1 register remains unchanged",
                   SLAVE1_REG, 32'h11223344);

        check_word("Slave 2 register remains unchanged",
                   SLAVE2_REG, 32'hCAFEBABE);


        // ----------------------------------------------------
        // Final summary
        // ----------------------------------------------------

        $display("\n==========================================");

        if (errors == 0)

            $display("ALL TESTS PASSED (%0d checks)", checks);

        else

            $display("%0d OF %0d CHECKS FAILED",
                     errors, checks);

        $display("==========================================");

        $finish;

    end

endmodule
