`timescale 1ns/1ps

module tb;

    // Clock and reset
    reg PCLK;
    reg PRESETn;

    // Request interface
    reg VALID;
    reg WRITE;
    reg [7:0] ADDR;
    reg [31:0] WDATA;
    reg [3:0] STRB;
    reg [2:0] PROT;
    reg [3:0] AUSER;
    reg [3:0] WUSER;

    // Slave ready controls
    reg READY1;
    reg READY2;

    // APB5 signals
    wire [7:0] PADDR;
    wire [31:0] PWDATA;
    wire [3:0] PSTRB;
    wire [2:0] PPROT;
    wire [3:0] PAUSER;
    wire [3:0] PWUSER;
    wire PWRITE;
    wire PSEL1;
    wire PSEL2;
    wire PENABLE;
    wire PWAKEUP;
    wire PREADY;
    wire PSLVERR;
    wire SETUP;
    wire IDLE;
    wire [31:0] RDATA_OUT;
    wire [3:0] PRUSER_OUT;
    wire [1:0] PBUSER_OUT;
    wire [31:0] SLAVE1_REG;
    wire [31:0] SLAVE2_REG;

    // Device under test
    apb5_top dut (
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
        .READY1(READY1),
        .READY2(READY2),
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
        .PBUSER_OUT(PBUSER_OUT),
        .SLAVE1_REG(SLAVE1_REG),
        .SLAVE2_REG(SLAVE2_REG)
    );

    // 10 ns clock
    initial PCLK = 1'b0;
    always #5 PCLK = ~PCLK;

    integer errors;
    integer checks;

    localparam NAME_BITS = 8 * 64;

    // Check a single-bit signal
    task check_bit;
        input [NAME_BITS-1:0] name;
        input actual;
        input expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("[%0t] FAIL: %0s actual=%b expected=%b",
                         $time, name, actual, expected);
            end
        end
    endtask

    // Check a 32-bit value
    task check_word;
        input [NAME_BITS-1:0] name;
        input [31:0] actual;
        input [31:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("[%0t] FAIL: %0s actual=%h expected=%h",
                         $time, name, actual, expected);
            end
        end
    endtask

    // Check a four-bit value
    task check_nibble;
        input [NAME_BITS-1:0] name;
        input [3:0] actual;
        input [3:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("[%0t] FAIL: %0s actual=%h expected=%h",
                         $time, name, actual, expected);
            end
        end
    endtask

    // Check a two-bit value
    task check_two_bits;
        input [NAME_BITS-1:0] name;
        input [1:0] actual;
        input [1:0] expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("[%0t] FAIL: %0s actual=%b expected=%b",
                         $time, name, actual, expected);
            end
        end
    endtask

    // Perform one APB transfer.
    // is_write: 1 = write, 0 = read
    // wait_cycles: number of ACCESS cycles with PREADY low
    task do_transfer;
        input is_write;
        input [7:0] addr;
        input [31:0] data;
        input [3:0] strobe;
        input integer wait_cycles;
        input expected_err;

        integer i;
        reg uses_slave2;
        reg [31:0] slave1_before;
        reg [31:0] slave2_before;

        begin
            uses_slave2 = addr[7];
            slave1_before = SLAVE1_REG;
            slave2_before = SLAVE2_REG;

            // Present the request while the master is IDLE.
            @(negedge PCLK);
            VALID = 1'b1;
            WRITE = is_write;
            ADDR = addr;
            WDATA = data;
            STRB = strobe;
            PROT = 3'b011;
            AUSER = 4'hA;
            WUSER = 4'h5;
            READY1 = 1'b1;
            READY2 = 1'b1;

            // Hold the selected slave in wait state if requested.
            if (wait_cycles > 0) begin
                if (uses_slave2)
                    READY2 = 1'b0;
                else
                    READY1 = 1'b0;
            end

            check_bit("Master IDLE before request", IDLE, 1'b1);

            // SETUP phase
            @(negedge PCLK);
            VALID = 1'b0;

            check_bit("SETUP state", SETUP, 1'b1);
            check_bit("PSEL1 address decode", PSEL1, ~uses_slave2);
            check_bit("PSEL2 address decode", PSEL2, uses_slave2);
            check_bit("PENABLE low in SETUP", PENABLE, 1'b0);
            check_bit("PWAKEUP asserted", PWAKEUP, 1'b1);
            check_bit("PWRITE correct", PWRITE, is_write);
            check_word("PADDR correct", {24'b0, PADDR}, {24'b0, addr});
            check_word("PWDATA correct", PWDATA, data);
            check_nibble("PSTRB correct", PSTRB,
                         is_write ? strobe : 4'b0000);
            check_nibble("PPROT correct", {1'b0, PPROT}, {1'b0, 3'b011});
            check_nibble("PAUSER correct", PAUSER, 4'hA);
            check_nibble("PWUSER correct", PWUSER, 4'h5);

            // ACCESS phase
            @(negedge PCLK);

            check_bit("PENABLE high in ACCESS", PENABLE, 1'b1);
            check_bit("Selected slave active", PSEL1 | PSEL2, 1'b1);

            // During wait states PREADY is low and the transfer must
            // remain in ACCESS with its control signals unchanged.
            for (i = 0; i < wait_cycles; i = i + 1) begin
                check_bit("PREADY low during wait state", PREADY, 1'b0);
                check_bit("PENABLE remains high during wait", PENABLE, 1'b1);
                check_word("Address stable during wait",
                           {24'b0, PADDR}, {24'b0, addr});
                check_word("Write data stable during wait", PWDATA, data);
                check_nibble("Strobe stable during wait", PSTRB,
                             is_write ? strobe : 4'b0000);
                @(negedge PCLK);
            end

            // Release the selected slave. Wait briefly for the
            // combinational PREADY path to settle before checking it.
            if (uses_slave2)
                READY2 = 1'b1;
            else
                READY1 = 1'b1;

            #1;

            check_bit("PREADY high after wait", PREADY, 1'b1);
            check_bit("PSLVERR final value", PSLVERR, expected_err);
            check_bit("PSEL remains active", PSEL1 | PSEL2, 1'b1);
            check_bit("PENABLE remains high", PENABLE, 1'b1);

            // The next active clock edge completes the transfer.
            @(negedge PCLK);

            check_bit("Master returns to IDLE", IDLE, 1'b1);
            check_bit("PSEL1 cleared after transfer", PSEL1, 1'b0);
            check_bit("PSEL2 cleared after transfer", PSEL2, 1'b0);
            check_bit("PENABLE cleared after transfer", PENABLE, 1'b0);
            check_bit("PWAKEUP cleared after transfer", PWAKEUP, 1'b0);

            // An errored write must not modify either slave register.
            if (is_write && expected_err) begin
                check_word("Slave 1 unchanged after error",
                           SLAVE1_REG, slave1_before);
                check_word("Slave 2 unchanged after error",
                           SLAVE2_REG, slave2_before);
            end

            VALID = 1'b0;
            READY1 = 1'b1;
            READY2 = 1'b1;
        end
    endtask

    // Main test sequence
    initial begin
        errors = 0;
        checks = 0;

        PCLK = 1'b0;
        PRESETn = 1'b0;
        VALID = 1'b0;
        WRITE = 1'b0;
        ADDR = 8'h00;
        WDATA = 32'h00000000;
        STRB = 4'b0000;
        PROT = 3'b000;
        AUSER = 4'b0000;
        WUSER = 4'b0000;
        READY1 = 1'b1;
        READY2 = 1'b1;

        $display("");
        $display("========================================");
        $display("       AMBA APB5 TESTBENCH STARTED");
        $display("========================================");

        // TEST 0: Reset
        $display("");
        $display("TEST 0: Reset");

        repeat (3) @(negedge PCLK);
        PRESETn = 1'b1;
        @(negedge PCLK);

        check_bit("IDLE after reset", IDLE, 1'b1);
        check_bit("PSEL1 after reset", PSEL1, 1'b0);
        check_bit("PSEL2 after reset", PSEL2, 1'b0);
        check_bit("PENABLE after reset", PENABLE, 1'b0);
        check_word("Slave 1 register after reset",
                   SLAVE1_REG, 32'h00000000);
        check_word("Slave 2 register after reset",
                   SLAVE2_REG, 32'h00000000);

        // TEST 1: Write to Slave 1
        $display("");
        $display("TEST 1: Write to Slave 1");

        do_transfer(1'b1, 8'h04, 32'h12345678,
                    4'b1111, 0, 1'b0);

        check_word("Slave 1 write result",
                   SLAVE1_REG, 32'h12345678);

        // TEST 2: Read from Slave 1
        $display("");
        $display("TEST 2: Read from Slave 1");

        do_transfer(1'b0, 8'h04, 32'h00000000,
                    4'b0000, 0, 1'b0);

        check_word("Slave 1 read data",
                   RDATA_OUT, 32'h12345678);

        // TEST 3: Write to Slave 2
        $display("");
        $display("TEST 3: Write to Slave 2");

        do_transfer(1'b1, 8'h84, 32'hAABBCCDD,
                    4'b1111, 0, 1'b0);

        check_word("Slave 2 write result",
                   SLAVE2_REG, 32'hAABBCCDD);

        // TEST 4: Read from Slave 2
        $display("");
        $display("TEST 4: Read from Slave 2");

        do_transfer(1'b0, 8'h84, 32'h00000000,
                    4'b0000, 0, 1'b0);

        check_word("Slave 2 read data",
                   RDATA_OUT, 32'hAABBCCDD);

        // TEST 5: Partial write using PSTRB
        $display("");
        $display("TEST 5: Partial write using PSTRB");

        do_transfer(1'b1, 8'h04, 32'h0000AA00,
                    4'b0010, 0, 1'b0);

        check_word("Partial write result",
                   SLAVE1_REG, 32'h1234AA78);

        // TEST 6: Wait states
        $display("");
        $display("TEST 6: Wait states");

        do_transfer(1'b1, 8'h04, 32'h87654321,
                    4'b1111, 2, 1'b0);

        check_word("Write result after wait states",
                   SLAVE1_REG, 32'h87654321);

        // TEST 7: User signals
        $display("");
        $display("TEST 7: User signals");

        do_transfer(1'b1, 8'h04, 32'h11223344,
                    4'b1111, 0, 1'b0);

        // PRUSER is captured by the master on a completed read.
        do_transfer(1'b0, 8'h04, 32'h00000000,
                    4'b0000, 0, 1'b0);

        check_nibble("PRUSER output", PRUSER_OUT, 4'h5);

        // TEST 8: Invalid address and slave error
        $display("");
        $display("TEST 8: Invalid address and slave error");

        do_transfer(1'b1, 8'h01, 32'hFFFFFFFF,
                    4'b1111, 0, 1'b1);

        check_two_bits("PBUSER error response",
                       PBUSER_OUT, 2'b10);

        // TEST 9: Read another address in the same single-register slave.
        // This slave returns its one register for every address, so the
        // expected value is the most recently written register value.
        $display("");
        $display("TEST 9: Read from another address in Slave 1");

        do_transfer(1'b0, 8'h08, 32'h00000000,
                    4'b0000, 0, 1'b0);

        check_word("Read data from Slave 1 register",
                   RDATA_OUT, 32'h11223344);

        // TEST 10: Reset during an active transfer
        $display("");
        $display("TEST 10: Reset during active transfer");

        @(negedge PCLK);
        VALID = 1'b1;
        WRITE = 1'b1;
        ADDR = 8'h04;
        WDATA = 32'hFFFFFFFF;
        STRB = 4'b1111;
        PROT = 3'b011;
        AUSER = 4'hA;
        WUSER = 4'h5;
        READY1 = 1'b1;
        READY2 = 1'b1;

        @(negedge PCLK);
        VALID = 1'b0;

        check_bit("SETUP before active reset", SETUP, 1'b1);

        @(negedge PCLK);
        check_bit("ACCESS before active reset", PENABLE, 1'b1);

        // Assert reset while the transfer is active.
        PRESETn = 1'b0;
        @(negedge PCLK);

        check_bit("IDLE after active reset", IDLE, 1'b1);
        check_bit("PSEL1 after active reset", PSEL1, 1'b0);
        check_bit("PSEL2 after active reset", PSEL2, 1'b0);
        check_bit("PENABLE after active reset", PENABLE, 1'b0);

        VALID = 1'b0;
        READY1 = 1'b1;
        READY2 = 1'b1;

        repeat (2) @(negedge PCLK);
        PRESETn = 1'b1;
        @(negedge PCLK);

        check_bit("IDLE after reset release", IDLE, 1'b1);

        // Final report
        $display("");
        $display("========================================");
        $display("             APB5 TEST REPORT");
        $display("========================================");
        $display("Total checks : %0d", checks);
        $display("Total errors : %0d", errors);

        if (errors == 0) begin
            $display("");
            $display("ALL TESTS PASSED!");
        end
        else begin
            $display("");
            $display("TESTS FAILED!");
            $display("Please check the failure messages above.");
        end

        $display("========================================");
        $finish;
    end

endmodule
