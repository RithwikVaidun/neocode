set -e

LOG_PATH="$HOME/rithwik/projects/neocode/neocode.log"  

# Clear log file
echo "Clearing log file..."
> "$LOG_PATH"

# Copy original file
echo "Setting up test file..."
cp fixtures/calc_v1.py output.py

# Clean up pending locks
echo "Cleaning pending locks..."
rm -rf ~/.ncc/pending/

# Run Claude to make a change
echo "Running Claude to add multiply function..."
claude -p "add a multiply function in @output.py" | tee -a "$LOG_PATH"

#  6    def subtract(a, b):                                                               
#  7        """Subtract b from a."""                                                      
#  8        return a - b                                                                  
#  9 +                                                                                    
# 10 +                                                                                    
# 11 +  def multiply(a, b):                                                               
# 12 +      """Multiply two numbers."""                                                   
# 13 +      return a * b                                  
